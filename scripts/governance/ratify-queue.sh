#!/usr/bin/env bash
# ratify-queue.sh - staging queue for changes that need HUMAN ratification
#
# Why this exists: the policy gate forbids the agent from self-approving
# strict-class (CONSTITUTION/AGENTS/governance/policy/cedar/settings.json/lockfiles) and
# mutation-class (edits to existing doctrine) changes. So the session doesn't
# stall on a per-file marker dance, the agent stages each proposed change here
# and reminds the human to run `/preflight --ratify`. The human reviews the staged
# diffs and applies them in one pass, staying in session. The apply Writes go
# through the policy gate, so the agent can't complete a strict/mutation write
# without the human approving it - the same protection that covers all doctrine
#
# Roles:
#   agent             → `stage`, `list`   (propose + surface; never applies)
#   /preflight --ratify → `list`, `show`, `clear` + gated Writes  (human applies)
#
# This is NOT a gate bypass: staging copies the PROPOSED content to a scratch
# entry for review. The real write to the strict/mutation target still goes
# through the gate, inside the human-invoked ratify flow
#
# Usage:
#   ratify-queue.sh stage <target-path> <proposed-file> <strict|mutation> <summary...>
#   ratify-queue.sh list
#   ratify-queue.sh show <id>
#   ratify-queue.sh clear <id> | --all
set -uo pipefail

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
Q="$ROOT/.agent/ratify-queue"

cmd="${1:-}"; shift 2>/dev/null || true

case "$cmd" in
  stage)
    target="${1:-}"; proposed="${2:-}"; class="${3:-}"; shift 3 2>/dev/null || true
    summary="$*"
    if [ -z "$target" ] || [ ! -f "$proposed" ] || [ -z "$summary" ] || { [ "$class" != "strict" ] && [ "$class" != "mutation" ]; }; then
        echo "usage: ratify-queue.sh stage <target-path> <proposed-file> <strict|mutation> <summary...>" >&2
        exit 2
    fi
    slug="$(printf '%s' "$target" | tr -c 'A-Za-z0-9' '_' | sed -E 's/_+/_/g; s/^_|_$//g' | tail -c 40)"
    id="$(date -u +%Y%m%dT%H%M%SZ)-${slug}"
    d="$Q/$id"; mkdir -p "$d"
    cp "$proposed" "$d/proposed"
    printf '%s\n' "$target"  > "$d/target"
    printf '%s\n' "$class"   > "$d/class"
    printf '%s\n' "$summary" > "$d/summary"
    base="$ROOT/$target"; [ -f "$base" ] || base=/dev/null
    diff -u "$base" "$proposed" > "$d/diff" 2>/dev/null || true
    echo "staged [$class] $target  (id: $id)"
    ;;
  list)
    if [ ! -d "$Q" ] || [ -z "$(ls -A "$Q" 2>/dev/null)" ]; then
        echo "ratify queue: empty"
        exit 0
    fi
    echo "Pending human ratification - run /preflight --ratify to review + apply:"
    echo ""
    for d in "$Q"/*/; do
        [ -d "$d" ] || continue
        printf '  %-7s %-50s %s\n' "[$(cat "$d/class" 2>/dev/null)]" "$(cat "$d/target" 2>/dev/null)" "$(basename "$d")"
        printf '          %s\n' "$(cat "$d/summary" 2>/dev/null)"
    done
    ;;
  show)
    id="${1:-}"; d="$Q/$id"
    [ -d "$d" ] || { echo "no such queue entry: $id" >&2; exit 2; }
    echo "id:      $id"
    echo "target:  $(cat "$d/target" 2>/dev/null)"
    echo "class:   $(cat "$d/class" 2>/dev/null)"
    echo "summary: $(cat "$d/summary" 2>/dev/null)"
    echo "proposed: $d/proposed"
    echo "--- diff (live target vs proposed) ---"
    cat "$d/diff" 2>/dev/null || echo "(no diff)"
    ;;
  clear)
    arg="${1:-}"
    if [ "$arg" = "--all" ]; then
        rm -rf "${Q:?}"/*/ 2>/dev/null || true
        echo "ratify queue cleared"
    elif [ -n "$arg" ] && [ -d "$Q/$arg" ]; then
        rm -rf "${Q:?}/$arg"
        echo "cleared $arg"
    else
        echo "usage: ratify-queue.sh clear <id> | --all" >&2
        exit 2
    fi
    ;;
  *)
    echo "usage: ratify-queue.sh {stage|list|show|clear}" >&2
    exit 2
    ;;
esac
