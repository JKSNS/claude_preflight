#!/usr/bin/env bash
# preflight-adopt.sh - adopt into an EXISTING project: bring claude_preflight into a
# project that already has its own hooks / CI / docs / agent rules
#
# Distinct from install.sh (new project). The contract here is SAFETY over completeness:
#   1. INVENTORY the target (read-only): what governance-ish assets already exist
#   2. PLAN before writing: classify every bundle component as ADD / CONFLICT / SKIP
#   3. PRESERVE local files. On --apply, additive (ADD) files are copied; CONFLICTs are
#      backed up and LEFT IN PLACE (never silently overwritten) unless --overwrite
#   4. EXPLAIN every action. Nothing destructive without a backup
#
#   preflight-adopt.sh [<target>]              inventory + plan (writes nothing)
#   preflight-adopt.sh [<target>] --apply      add new files; back up + skip conflicts
#   preflight-adopt.sh [<target>] --apply --overwrite   back up THEN overwrite conflicts
set -uo pipefail

# the bundle (this repo)
SOURCE="$(cd "$(dirname "$0")/../.." && pwd)"
TARGET="."; APPLY=0; OVERWRITE=0
for a in "$@"; do
    case "$a" in
        --apply) APPLY=1 ;;
        --overwrite) OVERWRITE=1 ;;
        --*) ;;
        *) TARGET="$a" ;;
    esac
done
TARGET="$(cd "$TARGET" 2>/dev/null && pwd || echo "")"
[ -z "$TARGET" ] && { echo "target dir not found" >&2; exit 1; }
if [ "$TARGET" = "$SOURCE" ]; then
    echo "Refusing to adopt the bundle into itself. Run from / point at the TARGET project." >&2
    exit 1
fi

bold(){ printf '\033[1m%s\033[0m\n' "$*"; }
add(){  printf '  \033[32mADD\033[0m      %s\n' "$*"; }
conf(){ printf '  \033[33mCONFLICT\033[0m %s\n' "$*"; }
skipl(){ printf '  \033[90mSKIP\033[0m     %s\n' "$*"; }

TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK="$TARGET/.agent/adopt-backups/$TS"

bold "claude_preflight adopt - target: $TARGET"
echo "  bundle: $SOURCE"
[ "$APPLY" = 1 ] && echo "  mode: APPLY${OVERWRITE:+ +overwrite} (backups: $BK)" || echo "  mode: PLAN (read-only)"
echo ""

# ── 1. inventory ─────────────────────────────────────────────────────────────
bold "1. Inventory (what the target already has)"
inv(){ if [ -e "$TARGET/$1" ]; then printf '  • present: %s\n' "$1"; else printf '  · absent:  %s\n' "$1"; fi; }
inv "AGENTS.md"; inv "CLAUDE.md"; inv ".claude/settings.json"
inv ".github/workflows"; inv "docs"; inv "governance"; inv "policy"
inv "memory"; inv "scripts"; inv "hooks"
EXIST_HOOKS=0
if [ -f "$TARGET/.claude/settings.json" ]; then
    EXIST_HOOKS="$(grep -coE '"command"' "$TARGET/.claude/settings.json" 2>/dev/null || echo 0)"
    printf '  • existing settings.json hooks (command entries): %s\n' "$EXIST_HOOKS"
fi
echo ""

# ── 2/3. plan + (optional) apply, component by component ─────────────────────
# Bundle components safe to ADOPT additively. Doctrine that would collide with the
# project's own rules (AGENTS.md, CLAUDE.md, settings.json) is treated as CONFLICT
# and never auto-overwritten - the operator reconciles those by hand
COMPONENTS=(
    "scripts/gate/cedar-eval.sh" "scripts/gate/agent-gate.sh" "scripts/governance/ratify-queue.sh"
    "scripts/governance/governance-check.sh" "scripts/lifecycle/preflight-doctor.sh"
    "scripts/lifecycle/preflight-upgrade.sh" "scripts/lifecycle/preflight-rollback.sh"
    "hooks/pre-tool-policy-gate.sh" "hooks/pre-bash-firewall.sh"
    "governance/policy/cedar"
    "tests/golden_shell.py" "tests/golden_filesystem.py"
    "tests/cedar_live.py" "tests/ship_surface_drift.py"
    "AGENTS.md" "CLAUDE.md" ".claude/settings.json"
)
DOCTRINE_CONFLICT="AGENTS.md CLAUDE.md .claude/settings.json"

bold "2. Plan"
n_add=0; n_conf=0; n_skip=0
# src rel -> target rel, with backup of any existing
do_copy(){
    local rel="$1"
    mkdir -p "$BK/$(dirname "$rel")" 2>/dev/null || true
    [ -e "$TARGET/$rel" ] && cp -r "$TARGET/$rel" "$BK/$rel"
    mkdir -p "$TARGET/$(dirname "$rel")" 2>/dev/null || true
    cp -r "$SOURCE/$rel" "$TARGET/$rel"
}
for rel in "${COMPONENTS[@]}"; do
    [ -e "$SOURCE/$rel" ] || continue
    is_doctrine=0; case " $DOCTRINE_CONFLICT " in *" $rel "*) is_doctrine=1 ;; esac
    if [ ! -e "$TARGET/$rel" ]; then
        add "$rel"; n_add=$((n_add+1))
        [ "$APPLY" = 1 ] && do_copy "$rel"
    elif diff -rq "$SOURCE/$rel" "$TARGET/$rel" >/dev/null 2>&1; then
        skipl "$rel (identical)"; n_skip=$((n_skip+1))
    else
        if [ "$is_doctrine" = 1 ]; then
            conf "$rel (EXISTING DOCTRINE - preserved; reconcile by hand, do not auto-merge)"
            n_conf=$((n_conf+1))
        elif [ "$APPLY" = 1 ] && [ "$OVERWRITE" = 1 ]; then
            conf "$rel (differs - backing up + overwriting per --overwrite)"; n_conf=$((n_conf+1)); do_copy "$rel"
        else
            conf "$rel (differs - preserved; backed up only. Use --overwrite to replace)"; n_conf=$((n_conf+1))
            [ "$APPLY" = 1 ] && { mkdir -p "$BK/$(dirname "$rel")"; cp -r "$TARGET/$rel" "$BK/$rel"; }
        fi
    fi
done
echo ""
bold "Summary: $n_add add · $n_conf conflict · $n_skip identical"
if [ "$APPLY" = 0 ]; then
    echo "PLAN only - nothing written. Re-run with --apply to add new files (conflicts stay preserved)."
else
    # ADR 0010 part 2: record that this project HAS been adopted. The gate hook uses this
    # to distinguish "never adopted" (stay inert - correct) from "adopted, then the
    # enforcement machinery disappeared" (tampering - deny). Without the marker, removing
    # agent-gate.sh silently turns the gate off and looks identical to an ungoverned repo
    mkdir -p "$TARGET/.agent"
    printf 'adopted=%s\nsource=%s\n' "$TS" "$SOURCE" > "$TARGET/.agent/.preflight-adopted"

    echo "Applied. Backups (incl. every pre-existing file touched): $BK"
    echo "NEXT (existing project): reconcile CONFLICT doctrine by hand, then ./scripts/lifecycle/preflight-doctor.sh"
    echo "Gate is NOT auto-wired into your settings.json - review .claude/settings.json conflict, then wire the PreToolUse hook intentionally."
fi
