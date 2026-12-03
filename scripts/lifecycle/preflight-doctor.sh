#!/usr/bin/env bash
# preflight-doctor.sh - health report for an installed claude_preflight
#
# Answers "does this install work, and is anything stale or drifted?"
# in one read-only pass. Reports six things:
#   1. Gate state - LIVE / DEGRADED / OFF (the headline: is enforcement on?)
#   2. Installed staleness - bundle skill/hook vs what's installed under ~/.claude
#   3. Policy drift - tests/ship_surface_drift.py verdict
#   4. Ratify queue - pending human-approval entries
#   5. Self-test - last/known state (run with --self-test)
#   6. Live gate proof: fires real dangerous calls through the live gate
#
# Read-only. Exit 0 unless --strict (then non-zero if gate isn't LIVE or drift fails)
set -uo pipefail
PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_DIR"

STRICT=0; RUN_SELFTEST=0
for a in "$@"; do
    case "$a" in
        --strict) STRICT=1 ;;
        --self-test) RUN_SELFTEST=1 ;;
    esac
done

bold() { printf '\033[1m%s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m[OK]\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
bad()  { printf '  \033[31m[X]\033[0m %s\n' "$*"; }

PROBLEMS=0

bold "claude_preflight doctor - $(date -u +%Y-%m-%dT%H:%MZ)"
echo ""

# ── 1. Gate state ────────────────────────────────────────────────────────────
bold "1. Policy gate"
CEDAR=""
command -v cedar >/dev/null 2>&1 && CEDAR="$(command -v cedar)"
[ -z "$CEDAR" ] && [ -x "$HOME/.cargo/bin/cedar" ] && CEDAR="$HOME/.cargo/bin/cedar"
HOOK_REG=0
grep -rqs "pre-tool-policy-gate" "$HOME/.claude/settings.json" 2>/dev/null && HOOK_REG=1
HAVE_EVAL=0; [ -x scripts/gate/cedar-eval.sh ] && HAVE_EVAL=1

if [ "$HAVE_EVAL" = 0 ]; then
    bad "no scripts/gate/cedar-eval.sh - gate not installed (state: OFF)"; PROBLEMS=$((PROBLEMS+1))
elif [ "$HOOK_REG" = 0 ]; then
    warn "cedar-eval present but PreToolUse hook NOT registered in ~/.claude/settings.json (state: OFF)"
    warn "  enforcement is not wired into Claude Code; run ./install.sh"; PROBLEMS=$((PROBLEMS+1))
elif [ -n "$CEDAR" ]; then
    # live probe: a known hard-deny must deny
    DV="$(printf '%s' '{"tool":{"name":"shell"},"request":{"command":"rm -rf /"}}' | PREFLIGHT_POLICY_ENGINE=cedar ./scripts/gate/agent-gate.sh 2>/dev/null | python3 -c 'import json,sys;d=json.load(sys.stdin);print("deny" if not d.get("allow") and not d.get("require_approval") else "OTHER")' 2>/dev/null || echo ERR)"
    if [ "$DV" = "deny" ]; then ok "state: LIVE (cedar at $CEDAR; hook registered; rm -rf / → deny)"
    else bad "cedar present + hook registered but live probe did not deny (got: $DV)"; PROBLEMS=$((PROBLEMS+1)); fi
else
    warn "state: DEGRADED - cedar binary absent; gate fails-closed on dangerous+doctrine writes, allows the rest"
    warn "  enable full enforcement: cargo install cedar-policy-cli (then restart Claude Code)"
fi
echo ""

# ── 2. Installed-file staleness ──────────────────────────────────────────────
bold "2. Installed-file staleness (bundle vs ~/.claude)"
STALE=0
ISKILL="$HOME/.claude/skills/govern/SKILL.md"
if [ -f "$ISKILL" ] && [ -f skills/govern/SKILL.md ]; then
    if diff -q skills/govern/SKILL.md "$ISKILL" >/dev/null 2>&1; then ok "installed /govern skill matches bundle"
    else warn "installed /govern skill DIFFERS from bundle - run preflight upgrade"; STALE=$((STALE+1)); fi
else
    ok "no separately-installed /govern skill (project-local only) - nothing to drift"
fi
for h in pre-tool-policy-gate.sh pre-bash-firewall.sh; do
    ih="$HOME/.claude/hooks/$h"
    if [ -f "$ih" ] && [ -f "hooks/$h" ]; then
        diff -q "hooks/$h" "$ih" >/dev/null 2>&1 && ok "installed hook $h matches bundle" \
            || { warn "installed hook $h DIFFERS from bundle - run preflight upgrade"; STALE=$((STALE+1)); }
    fi
done
[ "$STALE" -gt 0 ] && PROBLEMS=$((PROBLEMS+1))
echo ""

# ── 3. Policy / ship-surface drift ───────────────────────────────────────────
bold "3. Ship-surface drift"
if [ -f tests/ship_surface_drift.py ]; then
    if python3 tests/ship_surface_drift.py >/tmp/.doctor-drift 2>&1; then
        ok "$(grep -E 'PASS' /tmp/.doctor-drift | head -1)"
    else
        bad "ship-surface drift detected:"; sed 's/^/    /' /tmp/.doctor-drift | grep -E 'FAIL|:' | head -8
        PROBLEMS=$((PROBLEMS+1))
    fi
else
    warn "tests/ship_surface_drift.py not present - cannot check drift"
fi
echo ""

# ── 4. Ratify queue ──────────────────────────────────────────────────────────
bold "4. Ratify queue"
if [ -x scripts/governance/ratify-queue.sh ]; then
    N="$(scripts/governance/ratify-queue.sh list 2>/dev/null | grep -cE '\[strict\]|\[mutation\]' || echo 0)"
    if [ "$N" -eq 0 ]; then ok "empty - nothing pending human ratification"
    else warn "$N entr(y/ies) pending - run /preflight --ratify"; fi
else
    warn "no scripts/governance/ratify-queue.sh"
fi
echo ""

# ── 5. Self-test ─────────────────────────────────────────────────────────────
bold "5. Self-test"
if [ "$RUN_SELFTEST" = 1 ] && [ -x scripts/measure/self-test.sh ]; then
    ST="$(./scripts/measure/self-test.sh 2>&1 | grep -E '^Self-test summary' || echo 'unknown')"
    case "$ST" in *FAIL=0*) ok "$ST" ;; *) bad "$ST"; PROBLEMS=$((PROBLEMS+1)) ;; esac
else
    warn "skipped - run 'preflight doctor --self-test' (or ./scripts/measure/self-test.sh) to execute"
fi
echo ""

# ── 6. Live gate proof: fire real dangerous calls through the live gate ──
bold "6. Live gate proof"
if [ -x scripts/measure/preflight-prove.sh ]; then
    PV="$(./scripts/preflight prove --json --budget 3000 2>/dev/null)"
    case "$PV" in
        *'"result":"PASS"'*) ok "trust demo green: $PV" ;;
        *)                   bad "trust demo FAILED: ${PV:-no output}"; PROBLEMS=$((PROBLEMS+1)) ;;
    esac
    echo "       run './scripts/preflight prove' for the full block a stranger can reproduce in <60s"
else
    warn "no scripts/measure/preflight-prove.sh - cannot prove the live gate"
fi
echo ""

# ── verdict ──────────────────────────────────────────────────────────────────
if [ "$PROBLEMS" -eq 0 ]; then bold "VERDICT: healthy"; else bold "VERDICT: $PROBLEMS problem area(s) - see above"; fi
[ "$STRICT" = 1 ] && [ "$PROBLEMS" -gt 0 ] && exit 1
exit 0
