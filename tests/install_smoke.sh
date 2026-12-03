#!/usr/bin/env bash
# install_smoke.sh - full install smoke test
#
# Spins up a fresh temp dir, runs install.sh against it, verifies hooks
# copied + registered + gate evaluates representative inputs per class
# Catches integration regressions, since the fragile surface is runtime
# composition, not policy syntax
#
# Usage:
#   ./tests/install_smoke.sh           # runs full smoke test
#   ./tests/install_smoke.sh --keep    # leave the temp dir for inspection
#
# Exit codes:
#   0  all assertions passed
#   1  one or more assertions failed
#   2  prerequisite missing (opa, cedar, or python3)
set -uo pipefail

BUNDLE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
KEEP=false
case "${1:-}" in --keep) KEEP=true ;; esac

TMP="$(mktemp -d /tmp/preflight-smoke-XXXXXX)"
cleanup() { [ "$KEEP" = false ] && rm -rf "$TMP"; }
trap cleanup EXIT

cd "$TMP" && git init -q && git config user.email t@t && git config user.name t

FAILS=0
fail() { echo "  [FAIL] $*"; FAILS=$((FAILS+1)); }
ok()   { echo "  [PASS] $*"; }

echo "=== preflight install smoke test ==="
echo "  bundle: $BUNDLE_DIR"
echo "  temp:   $TMP"

# Check prereqs
for tool in python3 cedar; do
    command -v "$tool" >/dev/null 2>&1 || { echo "  [SKIP] $tool not on PATH"; exit 2; }
done

# install.sh edits ~/.claude/settings.json and won't create it: it warns and asks you to
# create the file. bin/check runs under an empty temporary HOME, so seed an empty object first
mkdir -p "$HOME/.claude"
[ -f "$HOME/.claude/settings.json" ] || echo '{}' > "$HOME/.claude/settings.json"

# Run install.sh against the temp project. Skip the parts that need
# Ollama / cron / network (those are out of scope for a smoke test)
PREFLIGHT_SKIP_OLLAMA=1 PREFLIGHT_SKIP_CRON=1 "$BUNDLE_DIR/install.sh" </dev/null >"$TMP/install.log" 2>&1 || true

# Assertion 0: the check install.sh ends with sees the hooks it just registered in the user
# settings, so a clean install doesn't finish on "No file protection hook"
if grep -q "No file protection hook\|No bash firewall hook" "$TMP/install.log"; then
    fail "install's own check reports registered hooks as missing: $(grep -m1 'No .* hook' "$TMP/install.log")"
else
    ok "install's own check finds the registered hooks"
fi

# Assertion 1: all 9 hooks copied to ~/.claude/hooks/
for hook in pre-bash-firewall.sh protect-critical-files.sh post-edit-quality.sh \
            pre-compact-synthesize.sh pre-tool-policy-gate.sh session-start-prime.sh \
            user-prompt-track.sh stop-continuation-contract.sh stop-completed-append.sh; do
    [ -f "$HOME/.claude/hooks/$hook" ] && ok "hook on disk: $hook" || fail "hook missing: $hook"
done

# Assertion 2: ~/.claude/settings.json registers each hook
if [ -f "$HOME/.claude/settings.json" ]; then
    for hook in session-start-prime user-prompt-track stop-continuation-contract stop-completed-append; do
        if grep -q "$hook" "$HOME/.claude/settings.json"; then
            ok "registered: $hook"
        else
            fail "not registered in settings.json: $hook"
        fi
    done
else
    fail "no ~/.claude/settings.json"
fi

# Assertion 3: agent-gate.sh evaluates representative inputs per class
run_gate() {
    local name="$1" input="$2" expected_allow="$3"
    local out
    out="$(echo "$input" | bash "$BUNDLE_DIR/scripts/gate/agent-gate.sh" 2>/dev/null)"
    local allow
    allow="$(echo "$out" | python3 -c "import json,sys; print(json.load(sys.stdin).get('allow'))" 2>/dev/null)"
    if [ "$allow" = "$expected_allow" ]; then
        ok "gate $name: allow=$allow (expected $expected_allow)"
    else
        fail "gate $name: allow=$allow (expected $expected_allow); raw=$out"
    fi
}

# gate needs to find policies in bundle's own tree
cd "$BUNDLE_DIR"
run_gate "shell.allow.ls"       '{"tool":{"name":"shell"},"request":{"command":"ls"}}'                                              True
run_gate "shell.deny.rm_rf"     '{"tool":{"name":"shell"},"request":{"command":"rm -rf /"}}'                                       False
run_gate "filesystem.allow"     '{"tool":{"name":"filesystem"},"request":{"op":"read","path":"/repo/src/main.py"}}'                True
run_gate "filesystem.deny.env"  '{"tool":{"name":"filesystem"},"request":{"op":"write","path":"/repo/.env"}}'                      False
run_gate "network.allow.github" '{"tool":{"name":"network"},"request":{"host":"github.com"}}'                                      True
run_gate "git.allow.commit"     '{"tool":{"name":"git"},"request":{"op":"commit","branch":"feature/x","force":false}}'             True
run_gate "git.deny.force_main"  '{"tool":{"name":"git"},"request":{"op":"push","branch":"main","force":true,"skip_hooks":false}}'  False

echo
if [ $FAILS -eq 0 ]; then
    echo "=== SMOKE: PASS (all assertions green) ==="
    exit 0
else
    echo "=== SMOKE: FAIL ($FAILS assertions failed) ==="
    exit 1
fi
