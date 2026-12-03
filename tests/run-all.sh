#!/usr/bin/env bash
# tests/run-all.sh - Run every test-*.sh and report pass/fail per file
#
# Scope: the legacy dash-named shell smoke suite (fresh + staleness). The
# OPA/Rego-era harnesses (test-governance-check / test-policy-gate /
# test-snapshot) were removed with the Rego->Cedar purge (ADR 0006); Cedar is
# the sole engine and its regression coverage lives in scripts/measure/self-test.sh
# (golden_shell, golden_filesystem, cedar_live, ...). Run that for the full
# gate matrix; this file is the quick legacy-shell check
set -uo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
BUNDLE="$(cd "$DIR/.." && pwd)"
export BUNDLE

CYAN='\033[0;36m'; GREEN='\033[0;32m'; RED='\033[0;31m'; NC='\033[0m'

PASSED=0
FAILED=0
FAILING_FILES=()

echo ""
echo -e "${CYAN}claude_preflight test suite${NC}"
echo -e "${CYAN}bundle: ${BUNDLE}${NC}"
echo ""

for t in "$DIR"/test-*.sh; do
    [ -x "$t" ] || chmod +x "$t"
    name="$(basename "$t" .sh)"
    if bash "$t"; then
        PASSED=$((PASSED + 1))
    else
        FAILED=$((FAILED + 1))
        FAILING_FILES+=("$name")
    fi
done

echo ""

if [ "$FAILED" -eq 0 ]; then
    echo -e "${GREEN}all ${PASSED} test file(s) passed${NC}"
    exit 0
else
    echo -e "${RED}${FAILED} test file(s) failed:${NC} ${FAILING_FILES[*]}"
    exit 1
fi
