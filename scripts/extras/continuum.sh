#!/usr/bin/env bash
# continuum.sh - state machine for /continuum slash command
#
# One wake, one action, an append-only log and no automatic scheduling, so
# it's re-fired by hand. The script only manages state; the agent that
# calls `/continuum step` decides what to do and does it
#
# Usage:
#   continuum.sh start "<goal-text>"     → prints new id
#   continuum.sh step [<id>]             → prints goal + latest log entry (agent reads, acts, then calls 'append')
#   continuum.sh append <id> "<entry>"   → append a timestamped entry to the log
#   continuum.sh status [<id>]           → print goal, status and the last 5 log entries
#   continuum.sh list                    → list all continuums
#   continuum.sh done <id>               → mark done
#   continuum.sh block <id> "<reason>"   → mark blocked + log reason

set -uo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)" || exit 1

ROOT=".agent/continuum"
mkdir -p "$ROOT"

most_recent_id() {
    ls -1 "$ROOT" 2>/dev/null | sort -r | head -1
}

require_id() {
    local id="${1:-}"
    [ -z "$id" ] && id="$(most_recent_id)"
    [ -z "$id" ] && { echo "[continuum] no continuum exists; use 'start' first" >&2; exit 1; }
    [ -d "$ROOT/$id" ] || { echo "[continuum] no such continuum: $id" >&2; exit 1; }
    echo "$id"
}

ts() { date -u +%Y%m%dT%H%M%SZ; }

cmd="${1:-}"
shift || true

case "$cmd" in
    start)
        goal="${1:-}"
        [ -z "$goal" ] && { echo "[continuum] start requires a goal text" >&2; exit 1; }
        id="$(ts)"
        mkdir -p "$ROOT/$id"
        printf '%s\n' "$goal" > "$ROOT/$id/goal.md"
        : > "$ROOT/$id/progress.md"
        echo "active" > "$ROOT/$id/status"
        echo "$id"
        ;;
    step)
        id="$(require_id "${1:-}")"
        echo "# Continuum $id"
        echo ""
        echo "## Goal"
        cat "$ROOT/$id/goal.md"
        echo ""
        echo "## Status: $(cat "$ROOT/$id/status" 2>/dev/null || echo unknown)"
        echo ""
        echo "## Last 5 progress entries"
        tail -50 "$ROOT/$id/progress.md" 2>/dev/null | tail -25
        echo ""
        echo "_Per skill contract: take ONE next action against this goal, then call:_"
        echo "_  scripts/extras/continuum.sh append $id \"<one-line entry describing what you just did>\"_"
        ;;
    append)
        id="$(require_id "${1:-}")"
        entry="${2:-}"
        [ -z "$entry" ] && { echo "[continuum] append requires entry text" >&2; exit 1; }
        # Append-only - never rewrite
        printf '### %s\n%s\n\n' "$(ts)" "$entry" >> "$ROOT/$id/progress.md"
        echo "[continuum] appended to $ROOT/$id/progress.md"
        ;;
    status)
        id="$(require_id "${1:-}")"
        # grep -c with no matches exits 1 but prints 0; suppress the exit
        # so the chain doesn't break under `set -uo pipefail`
        n=$(grep -c '^### ' "$ROOT/$id/progress.md" 2>/dev/null || true)
        echo "id: $id"
        echo "status: $(cat "$ROOT/$id/status" 2>/dev/null || echo unknown)"
        echo "goal: $(head -1 "$ROOT/$id/goal.md" 2>/dev/null)"
        echo "progress entries: ${n:-0}"
        echo ""
        echo "Last 5:"
        grep -E '^### ' "$ROOT/$id/progress.md" 2>/dev/null | tail -5 || true
        ;;
    list)
        for d in "$ROOT"/*/; do
            [ -d "$d" ] || continue
            id="$(basename "$d")"
            status="$(cat "$d/status" 2>/dev/null || echo unknown)"
            goal="$(head -1 "$d/goal.md" 2>/dev/null | cut -c1-60)"
            printf '%-22s  %-8s  %s\n' "$id" "$status" "$goal"
        done
        ;;
    done)
        id="$(require_id "${1:-}")"
        echo "done" > "$ROOT/$id/status"
        printf '### %s\nMARKED DONE.\n\n' "$(ts)" >> "$ROOT/$id/progress.md"
        echo "[continuum] $id → done"
        ;;
    block)
        id="$(require_id "${1:-}")"
        reason="${2:-(no reason given)}"
        echo "blocked" > "$ROOT/$id/status"
        printf '### %s\nBLOCKED: %s\n\n' "$(ts)" "$reason" >> "$ROOT/$id/progress.md"
        # Surface it in the operator queue when the project has one
        if [ -f OPERATOR_QUEUE.md ]; then
            printf -- '- [continuum/%s] blocked: %s\n' "$id" "$reason" >> OPERATOR_QUEUE.md
        fi
        echo "[continuum] $id → blocked: $reason"
        ;;
    ""|help|--help|-h)
        cat <<EOF
continuum.sh - state machine for /continuum
  start "<goal>"               → start new continuum
  step [<id>]                  → print goal + progress for next action
  append <id> "<entry>"        → log one progress entry
  status [<id>]                → show goal + status + last 5
  list                         → list all
  done <id>                    → mark done
  block <id> "<reason>"        → mark blocked + surface to OPERATOR_QUEUE.md
EOF
        ;;
    *)
        echo "[continuum] unknown command: $cmd (try 'help')" >&2
        exit 1
        ;;
esac
