#!/usr/bin/env bash
# install_smoke_onboarding.sh - covers the /preflight onboarding flow,
# feature dispatcher, --refresh omnibus, and docs/COMMANDS.md script presence
#
# Complements tests/install_smoke.sh (which covers hook registration + gate
# eval). Promises drifting from behavior are a bigger risk than any one
# script, so this asserts the onboarding promises hold
#
# Exit 0 if all green; 1 if any fail

set -uo pipefail

KEEP=0
[ "${1:-}" = "--keep" ] && KEEP=1

SOURCE="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
TMP="$(mktemp -d -t preflight-onboard-smoke-XXXXXX)"
trap '[ "$KEEP" = "0" ] && rm -rf "$TMP" || echo "[smoke] kept: $TMP"' EXIT

FAIL=0; PASS=0
ok()   { PASS=$((PASS+1)); echo "  [PASS] $*"; }
fail() { FAIL=$((FAIL+1)); echo "  [FAIL] $*"; }
log()  { echo ""; echo "=== $* ==="; }

cd "$TMP"
git init -q target
cd target
echo "# smoke target" > README.md
git -c user.name=smoke -c user.email=smoke@local add -A
git -c user.name=smoke -c user.email=smoke@local commit -qm "init"

log "Phase 1: install.sh into temp target"
if "$SOURCE/install.sh" >/tmp/onboard-install.log 2>&1; then
    ok "install.sh ran"
else
    fail "install.sh crashed (see /tmp/onboard-install.log)"
fi
[ -x scripts/lifecycle/preflight.sh ]         && ok "scripts/lifecycle/preflight.sh executable"        || fail "preflight.sh missing"
[ -x scripts/lifecycle/preflight-feature.sh ] && ok "scripts/lifecycle/preflight-feature.sh executable"|| fail "preflight-feature.sh missing"
[ -f .agent/preflight-source.path ] && ok ".agent/preflight-source.path recorded"  || fail "source.path missing"

log "Phase 2: install footprint is CORE-only (optional features NOT auto-copied)"
[ ! -f scripts/extras/milestone.sh ] && ok "milestone.sh NOT auto-installed (opt-in correct)" || fail "milestone.sh leaked"
[ ! -f scripts/extras/soul.sh ]      && ok "soul.sh NOT auto-installed (opt-in correct)"      || fail "soul.sh leaked"
[ ! -f MILESTONES.md ]        && ok "MILESTONES.md NOT auto-seeded (opt-in correct)"  || fail "MILESTONES.md leaked"

log "Phase 3: preflight-feature.sh status"
if scripts/lifecycle/preflight-feature.sh status >/tmp/onboard-status.log 2>&1; then
    ok "status dispatcher ran"
    for feat in ollama graph goal soul council; do
        grep -q "$feat" /tmp/onboard-status.log && ok "status reports $feat" || fail "status missing $feat"
    done
else
    fail "status dispatcher crashed"
fi

log "Phase 4: feature install + status + uninstall round-trip"
if scripts/lifecycle/preflight-feature.sh install goal >/tmp/onboard-goal.log 2>&1; then
    ok "install goal succeeded"
    [ -x scripts/extras/milestone.sh ] && ok "milestone.sh present post-install" || fail "milestone.sh still missing"
    [ -f MILESTONES.md ]        && ok "MILESTONES.md seeded post-install" || fail "MILESTONES.md not seeded"
else
    fail "install goal crashed (see /tmp/onboard-goal.log)"
fi
if scripts/lifecycle/preflight-feature.sh status goal 2>/dev/null | grep -q "installed"; then
    ok "status goal: installed"
else
    fail "status goal didn't report installed"
fi
if scripts/lifecycle/preflight-feature.sh remove goal >/tmp/onboard-goal-rm.log 2>&1; then
    ok "remove goal succeeded"
    [ ! -f scripts/extras/milestone.sh ] && ok "milestone.sh removed" || fail "milestone.sh persisted"
else
    fail "remove goal crashed"
fi

log "Phase 5: preflight.sh --refresh omnibus"
if scripts/lifecycle/preflight.sh --refresh >/tmp/onboard-refresh.log 2>&1; then
    ok "preflight.sh --refresh ran"
    grep -q "Report:" /tmp/onboard-refresh.log && ok "report path emitted" || fail "no Report: line"
    ls .agent/refresh-*.md >/dev/null 2>&1 && ok ".agent/refresh-*.md created" || fail "no refresh report file"
else
    fail "--refresh crashed (see /tmp/onboard-refresh.log)"
fi

log "Phase 6: docs/COMMANDS.md advertised scripts exist in source bundle"
DOCS="$SOURCE/docs/COMMANDS.md"
if [ -f "$DOCS" ]; then
    MISSING=0
    while IFS= read -r rel; do
        [ -z "$rel" ] && continue
        rel="${rel#./}"
        if [ ! -f "$SOURCE/$rel" ]; then
            fail "docs/COMMANDS.md advertises missing script: $rel"
            MISSING=$((MISSING+1))
        fi
    done < <(grep -oE '\./scripts/[a-z-]+\.sh' "$DOCS" | sort -u | sed 's/`//g')
    [ "$MISSING" = "0" ] && ok "all docs/COMMANDS.md advertised scripts present in source"
else
    fail "docs/COMMANDS.md missing in source bundle"
fi

log "Phase 7: install.sh Next-steps mentions /preflight as the first action"
if grep -A2 "Next steps:" "$SOURCE/install.sh" | head -3 | grep -q "/preflight"; then
    ok "install.sh Next-steps surfaces /preflight"
else
    fail "install.sh Next-steps doesn't lead with /preflight"
fi

log "Phase 8: cedar bundle + cedar-eval.sh installed (validation finding 2026-05-17)"
[ -x scripts/gate/cedar-eval.sh ] && ok "cedar-eval.sh installed" || fail "cedar-eval.sh missing (gate would silently fail)"
[ -d governance/policy/cedar ] && ok "Cedar policy bundle installed" || fail "cedar/ bundle missing"
[ -f governance/policy/cedar/agent.cedar ] && ok "agent.cedar policy file present" || fail "agent.cedar missing"

log "Phase 9: gate fails-CLOSED when cedar-eval is removed (regression test)"
if [ -x scripts/gate/cedar-eval.sh ] && [ -x scripts/gate/agent-gate.sh ]; then
    mv scripts/gate/cedar-eval.sh scripts/gate/cedar-eval.sh.regression-test
    # Need governance/policy for the gate to even attempt - install.sh doesn't
    # scaffold this. Skip the closed-test if no policy/
    if [ -d governance/policy ] || [ -d policy ]; then
        OUT=$(echo '{"tool":{"name":"shell"},"request":{"command":"ls -la"}}' | bash scripts/gate/agent-gate.sh 2>/dev/null)
        if echo "$OUT" | grep -q '"allow": false' && echo "$OUT" | grep -q "fail-closed"; then
            ok "gate fails-CLOSED with explanatory reason when cedar-eval missing"
        else
            fail "gate did NOT fail closed when cedar-eval missing - silent-allow regression! Got: $OUT"
        fi
    else
        ok "skip (no policy/ scaffolded; gate needs /preflight govern first)"
    fi
    mv scripts/gate/cedar-eval.sh.regression-test scripts/gate/cedar-eval.sh
fi

echo ""
echo "================================================================"
echo "ONBOARDING SMOKE: PASS=$PASS  FAIL=$FAIL"
echo "Target: $TMP/target"
echo "================================================================"

[ "$FAIL" -eq 0 ] && exit 0 || exit 1
