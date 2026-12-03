#!/usr/bin/env bash
# preflight-premerge.sh - the gate you run before merging a feature branch into the
# default branch. ADR 0004: enforcement is hooks, tests and self-test, not CI, so this
# is a local pre-merge guard, not a pipeline. Exits non-zero (don't merge) on any
# failure, naming the reason. Pair with the optional pre-push git hook (see --install-hook)
#
#   preflight-premerge.sh                  run the gate and print whether it's safe to merge
#   preflight-premerge.sh --install-hook   install a git pre-push hook that runs this
#                                          only when pushing the default branch
set -uo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
DEFAULT_BRANCH="${PREFLIGHT_DEFAULT_BRANCH:-main}"

if [ "${1:-}" = "--install-hook" ]; then
    HOOK=".git/hooks/pre-push"
    cat > "$HOOK" <<HK
#!/usr/bin/env bash
# claude_preflight pre-merge gate - blocks pushing the default branch if the local
# guard is red. Feature-branch pushes pass through untouched
while read -r _ _ remote_ref _; do
    case "\$remote_ref" in
        refs/heads/${DEFAULT_BRANCH})
            echo "[pre-push] ${DEFAULT_BRANCH} push - running pre-merge gate..."
            ./scripts/measure/preflight-premerge.sh || { echo "[pre-push] BLOCKED: pre-merge gate red"; exit 1; }
            ;;
    esac
done
exit 0
HK
    chmod +x "$HOOK"
    echo "installed .git/hooks/pre-push - pre-merge gate runs on '${DEFAULT_BRANCH}' pushes only"
    exit 0
fi

fail=0
bold(){ printf '\033[1m%s\033[0m\n' "$*"; }
ok(){ printf '  \033[32m[OK]\033[0m %s\n' "$*"; }
bad(){ printf '  \033[31m[X]\033[0m %s\n' "$*"; fail=$((fail+1)); }

bold "pre-merge gate - $(git rev-parse --abbrev-ref HEAD) → ${DEFAULT_BRANCH}"

# 1. full self-test (goldens, cedar_live, ship_surface_drift, claim_source_check,
#    acceptance_matrix, ab_replay, post_write_lint - the whole guard)
if ./scripts/measure/self-test.sh >/tmp/.premerge-selftest 2>&1; then
    ok "$(grep -E '^Self-test summary' /tmp/.premerge-selftest)"
else
    bad "self-test RED - $(grep -E '^Self-test summary' /tmp/.premerge-selftest); see /tmp/.premerge-selftest"
fi

# 2. doctor --strict (gate LIVE, no ship-surface drift, no installed-file staleness)
if [ -x scripts/lifecycle/preflight-doctor.sh ]; then
    if ./scripts/lifecycle/preflight-doctor.sh --strict >/tmp/.premerge-doctor 2>&1; then
        ok "doctor --strict: healthy (gate LIVE, no drift)"
    else
        bad "doctor --strict flagged problems - $(grep -E 'VERDICT' /tmp/.premerge-doctor | head -1)"
    fi
fi

# 3. ratify queue empty (no unratified doctrine riding along)
if [ -x scripts/governance/ratify-queue.sh ]; then
    n="$(scripts/governance/ratify-queue.sh list 2>/dev/null | grep -cE '\[strict\]|\[mutation\]')"; n="${n:-0}"
    [ "$n" -eq 0 ] && ok "ratify queue empty" || bad "$n entr(y/ies) pending ratification - apply or drop before merge"
fi

# 4. working tree clean (ignore regenerable/auto-appended artifacts: the code
#    graph, the session log, and the failure ledger - hooks touch these constantly,
#    they aren't merge-blocking source changes)
dirty="$(git status --porcelain 2>/dev/null | grep -vE 'graphify-out|SESSION_LOG|memory/failures' | wc -l | tr -d ' ')"
[ "$dirty" -eq 0 ] && ok "working tree clean" || bad "$dirty uncommitted change(s) - commit or stash before merge"

echo ""
if [ "$fail" -eq 0 ]; then bold "SAFE TO MERGE → ${DEFAULT_BRANCH}"; exit 0
else bold "DO NOT MERGE - $fail blocker(s) above"; exit 1; fi
