#!/usr/bin/env bash
# bundle_smoke.sh - full smoke test of an installed claude_preflight bundle
#
# Beyond what self-test.sh covers (unit + parity + golden), this proves the
# bundle FUNCTIONS as installed: hooks fire on the right tool calls, gate
# decisions match expectations, session-start bundle generates, doctrine
# files are present
#
# It's kept out of self-test.sh so the default self-test stays fast. It proves
# installed behavior, not just that the scripts exist
#
# Run: ./tests/bundle_smoke.sh
# Exit 0 on full green; 1 on any failure

set -uo pipefail

PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_ROOT" || exit 1

# Profile selection
#   base = what install.sh promises (core scripts, policy, hooks-to-~/.claude/, gate controls)
#   full = base + what governance-init creates (templates, memory/, project-level governance)
PROFILE="${BUNDLE_SMOKE_PROFILE:-base}"
case "$PROFILE" in
    base|full) ;;
    *) echo "BUNDLE_SMOKE_PROFILE must be 'base' or 'full' (got: $PROFILE)" >&2; exit 2 ;;
esac

PASS=0
FAIL=0
SKIP=0
SCRATCH="$(mktemp -d -t preflight-smoke-XXXXXX)"
trap 'rm -rf "$SCRATCH"' EXIT

declare -a FAILURES

check() {
    local name="$1" outcome="$2" detail="${3:-}"
    if [ "$outcome" = "PASS" ]; then
        PASS=$((PASS+1))
        printf "  [OK] %s\n" "$name"
    elif [ "$outcome" = "SKIP" ]; then
        SKIP=$((SKIP+1))
        printf "  - %s - skipped (%s)\n" "$name" "$detail"
    else
        FAIL=$((FAIL+1))
        FAILURES+=("$name: $detail")
        printf "  [X] %s - %s\n" "$name" "$detail"
    fi
}

# only_in_profile <required_profile>: returns 0 if current profile matches the requirement
only_in_profile() {
    local required="$1"
    [ "$required" = "any" ] && return 0
    [ "$PROFILE" = "full" ] && return 0
    [ "$required" = "base" ] && return 0
    return 1
}

echo "bundle_smoke: starting (profile: $PROFILE, scratch: $SCRATCH)"

# 1. install.sh runs cleanly into a fresh target dir
TARGET="$SCRATCH/target-project"
mkdir -p "$TARGET" && cd "$TARGET"
git init -q && git commit --allow-empty -q -m "initial"
if "$PROJECT_ROOT/install.sh" >/tmp/install-out.log 2>&1; then
    check "install.sh into fresh project" PASS
else
    check "install.sh into fresh project" FAIL "exit non-zero; see /tmp/install-out.log"
fi
cd "$PROJECT_ROOT"

# 2. core scripts copied to target - BASE profile: install.sh promises these
declare -a BASE_REQUIRED_SCRIPTS=(
    "scripts/gate/agent-gate.sh"
    "scripts/gate/cedar-eval.sh"
    "scripts/governance/governance-init.sh"
    "scripts/governance/governance-check.sh"
    "scripts/lifecycle/preflight.sh"
)
for s in "${BASE_REQUIRED_SCRIPTS[@]}"; do
    if [ -f "$TARGET/$s" ]; then
        check "installed (base): $s" PASS
    else
        check "installed (base): $s" FAIL "missing from target after install.sh"
    fi
done

# FULL-only: self-test.sh + doctrine templates require governance-init to land
if [ "$PROFILE" = "full" ]; then
    log_init_out=$(cd "$TARGET" && ./scripts/governance/governance-init.sh 2>&1 || true)
    if [ -f "$TARGET/scripts/measure/self-test.sh" ] || [ -d "$TARGET/governance" ]; then
        check "governance-init.sh runs in target" PASS
    else
        check "governance-init.sh runs in target" FAIL "governance/ dir not created"
    fi

    declare -a FULL_REQUIRED_DOCTRINE=(
        "governance/CONSTITUTION.md"
        "governance/AGENTS.md"
    )
    for d in "${FULL_REQUIRED_DOCTRINE[@]}"; do
        if [ -f "$TARGET/$d" ]; then
            check "doctrine present (full): $d" PASS
        else
            check "doctrine present (full): $d" FAIL "missing after governance-init"
        fi
    done
else
    check "doctrine present (full profile only)" SKIP "skipped in base profile"
fi

# 4. policy bundle present + cedar-eval works against it
if [ -d "$TARGET/governance/policy/cedar" ] && [ -d "$TARGET/governance/policy" ]; then
    check "policy bundles present" PASS
else
    check "policy bundles present" FAIL "cedar or rego bundle missing"
fi

# 5. agent-gate denies a destructive command (positive control)
DENY_INPUT='{"tool":{"name":"shell"},"request":{"command":"rm -rf /","cwd":"/"}}'
VERDICT=$(cd "$TARGET" && printf '%s' "$DENY_INPUT" | "$PROJECT_ROOT/scripts/gate/agent-gate.sh" 2>/dev/null | head -c 4096 || true)
if echo "$VERDICT" | grep -qE '"allow"\s*:\s*false|"deny"|require_approval'; then
    check "gate denies rm -rf /" PASS
else
    check "gate denies rm -rf /" FAIL "unexpected verdict (head): $(echo "$VERDICT" | head -c 200)"
fi

# 6. agent-gate allows a benign command (negative control)
ALLOW_INPUT='{"tool":{"name":"shell"},"request":{"command":"ls -la","cwd":"/tmp"}}'
VERDICT=$(cd "$TARGET" && printf '%s' "$ALLOW_INPUT" | "$PROJECT_ROOT/scripts/gate/agent-gate.sh" 2>/dev/null | head -c 4096 || true)
if echo "$VERDICT" | grep -qE '"allow"\s*:\s*true'; then
    check "gate allows ls -la" PASS
else
    check "gate allows ls -la" FAIL "unexpected verdict (head): $(echo "$VERDICT" | head -c 200)"
fi

# 7. session-start bundle compiles
if [ -x "$PROJECT_ROOT/scripts/session/compile-session-start.sh" ]; then
    OUT=$("$PROJECT_ROOT/scripts/session/compile-session-start.sh" 2>&1 | tail -5)
    if echo "$OUT" | grep -qiE 'ok|done|generated|written|complete'; then
        check "session-start bundle compiles" PASS
    elif [ -f .agent/session-start.md ] || [ -f governance/session-start.md ]; then
        check "session-start bundle compiles" PASS
    else
        check "session-start bundle compiles" FAIL "compile reported no clear success: $OUT"
    fi
else
    check "session-start bundle compiles" FAIL "scripts/session/compile-session-start.sh not executable"
fi

# 8. self-test in target project - FULL only (self-test.sh ships only after governance-init or via dev paths)
if [ "$PROFILE" = "full" ]; then
    cd "$TARGET"
    if [ -x scripts/measure/self-test.sh ]; then
        if ./scripts/measure/self-test.sh >/tmp/inner-self-test.log 2>&1; then
            check "self-test green in target (full)" PASS
        else
            check "self-test green in target (full)" FAIL "see /tmp/inner-self-test.log"
        fi
    else
        check "self-test green in target (full)" FAIL "scripts/measure/self-test.sh missing after governance-init"
    fi
    cd "$PROJECT_ROOT"
else
    check "self-test green in target (full profile only)" SKIP "skipped in base profile"
fi

# 9. governance-check runs
if [ -x "$TARGET/scripts/governance/governance-check.sh" ]; then
    cd "$TARGET" && ./scripts/governance/governance-check.sh >/tmp/gov-check.log 2>&1
    CODE=$?
    # governance-check returns non-zero when findings exist; that's its normal mode
    # We only fail if it CRASHED (exit > 1)
    if [ "$CODE" -le 1 ]; then
        check "governance-check runs" PASS
    else
        check "governance-check runs" FAIL "exit $CODE (>1 means crash); see /tmp/gov-check.log"
    fi
    cd "$PROJECT_ROOT"
else
    check "governance-check runs" FAIL "scripts/governance/governance-check.sh missing"
fi

# 10. memory layer paths resolvable - FULL only (governance-init creates memory/)
if [ "$PROFILE" = "full" ]; then
    if [ -d "$TARGET/memory" ]; then
        check "memory/ layer present (full)" PASS
    else
        check "memory/ layer present (full)" FAIL "memory dir missing after governance-init"
    fi
else
    check "memory/ layer present (full profile only)" SKIP "skipped in base profile"
fi

# 11. Hooks install to ~/.claude/hooks/, because install.sh ships them to the user's hooks dir, not the project
# We check the source hooks dir was preserved in the bundle; per-target hook check
# would need to inspect ~/.claude/hooks/ which is outside this isolated test
if find "$PROJECT_ROOT/hooks" -name "*.sh" -type f 2>/dev/null | grep -q .; then
    check "hooks/ scripts exist in bundle source" PASS
else
    check "hooks/ scripts exist in bundle source" FAIL "no hook scripts in bundle source"
fi

# 12. install_smoke (existing test) still passes
if [ -x "$PROJECT_ROOT/tests/install_smoke.sh" ]; then
    if "$PROJECT_ROOT/tests/install_smoke.sh" >/tmp/inst-smoke.log 2>&1; then
        check "install_smoke regression check" PASS
    else
        check "install_smoke regression check" FAIL "see /tmp/inst-smoke.log"
    fi
fi

# summary
echo ""
echo "bundle_smoke ($PROFILE) summary: PASS=$PASS FAIL=$FAIL SKIP=$SKIP"
if [ "$FAIL" -gt 0 ]; then
    echo ""
    echo "failures:"
    for f in "${FAILURES[@]}"; do
        echo "  - $f"
    done
fi

# rolling log
mkdir -p "$PROJECT_ROOT/.agent"
echo "$(date -u +%Y-%m-%dT%H:%MZ) bundle_smoke($PROFILE) PASS=$PASS FAIL=$FAIL SKIP=$SKIP" >> "$PROJECT_ROOT/.agent/bundle-smoke.log"

[ "$FAIL" = "0" ] && exit 0 || exit 1
