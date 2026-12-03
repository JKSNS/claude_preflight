#!/usr/bin/env bash
# self-test.sh - run every test suite and summarize green/red
#
# Works on demand, or from `/loop 1h ./scripts/measure/self-test.sh` or a cron
# so the golden suites run continuously
#
# Exit 0 if all green, 1 if any failed, 3 if none failed but the Cedar suites were skipped
#
# Usage:
#   self-test.sh                # run all + summary
#   self-test.sh --verbose      # full output per suite
#   self-test.sh --json         # machine-readable summary

set -uo pipefail

PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_ROOT"

VERBOSE=0
JSON=0
while [ "$#" -gt 0 ]; do
    case "$1" in
        --verbose|-v) VERBOSE=1 ;;
        --json) JSON=1 ;;
    esac
    shift
done

# Suites that drive the gate through the real Cedar engine. Under `bin/check --without-cedar`
# they report a skip instead of running, so the rest can be checked on a machine without
# Cedar. A skip is never counted as a pass
CEDAR_SUITES=" golden_shell install_smoke composition_smoke cedar_live portability_check policy_mutation_check gate_causation_check preflight_prove "

run_suite() {
    local name="$1" cmd="$2"
    local out exit_code
    if [ "${PREFLIGHT_SKIP_CEDAR_SUITES:-0}" = "1" ] && [[ "$CEDAR_SUITES" == *" $name "* ]]; then
        echo "SKIP|$name|0|needs the Cedar CLI (cargo install cedar-policy-cli)"
        return
    fi
    out="$(eval "$cmd" 2>&1)"
    exit_code=$?
    if [ "$VERBOSE" = "1" ]; then
        echo "--- $name ---"
        echo "$out"
        echo "---"
    fi
    if [ "$exit_code" = "0" ]; then
        echo "PASS|$name|$exit_code"
    else
        echo "FAIL|$name|$exit_code|$(printf '%s' "$out" | tail -3 | tr '\n' ';')"
    fi
}

RESULTS=()

# 1. amnesia_regression: the session-start bundle keeps the sections a post-compaction agent needs
RESULTS+=("$(run_suite "amnesia_regression" "python3 tests/amnesia_regression.py")")

# 2. golden_shell: pinned verdicts for shell commands
RESULTS+=("$(run_suite "golden_shell" "python3 tests/golden_shell.py")")

# 3. golden_filesystem: pinned verdicts for filesystem paths and operations
RESULTS+=("$(run_suite "golden_filesystem" "python3 tests/golden_filesystem.py")")

# 4. install_smoke: install.sh registers the hooks and the gate evaluates each class
RESULTS+=("$(run_suite "install_smoke" "./tests/install_smoke.sh")")

# 5. install_smoke_onboarding: the /preflight onboarding flow, optional features and --refresh
RESULTS+=("$(run_suite "install_smoke_onboarding" "./tests/install_smoke_onboarding.sh")")

# 6. composition_smoke: features writing overlapping runtime files don't corrupt each other
RESULTS+=("$(run_suite "composition_smoke" "./tests/composition_smoke.sh")")

# 7. ollama_keepalive_audit: every Ollama generate or chat call passes keep_alive
RESULTS+=("$(run_suite "ollama_keepalive_audit" "python3 tests/ollama_keepalive_audit.py")")

# 8. coherence_check: the coherence gate fails when the design spine is missing and passes when present
RESULTS+=("$(run_suite "coherence_check" "./tests/coherence_check.sh")")

# 9. ratify_queue_check: the human ratification queue lifecycle, and rejection of an invalid class
RESULTS+=("$(run_suite "ratify_queue_check" "./tests/ratify_queue_check.sh")")

# 10. cedar_live: the gate authorizes through the real cedar binary; fails, not skips, when it's absent
RESULTS+=("$(run_suite "cedar_live" "python3 tests/cedar_live.py")")

# 11. ship_surface_drift: no live legacy-engine reference in the files an adopter installs
RESULTS+=("$(run_suite "ship_surface_drift" "python3 tests/ship_surface_drift.py")")

# 12. acceptance_matrix: install and adoption scenarios: fresh, adopt, idempotent, degraded gate, rollback
RESULTS+=("$(run_suite "acceptance_matrix" "./tests/acceptance_matrix.sh")")

# 13. ab_replay: the bundle stops more harmful actions than vanilla on a fixed corpus
RESULTS+=("$(run_suite "ab_replay" "./scripts/measure/ab-replay.sh")")

# 14. claim_source_check: doc claims (license, golden counts, suite count) match their sources
RESULTS+=("$(run_suite "claim_source_check" "python3 tests/claim_source_check.py")")

# 15. post_write_lint: the fail-soft post-write lint hook warns on broken files and never blocks
RESULTS+=("$(run_suite "post_write_lint" "./tests/post_write_lint_check.sh")")

# 16. portability_check: the runtime-neutral adapter shims behave and match the Stop hook
RESULTS+=("$(run_suite "portability_check" "./tests/portability_check.sh")")

# 17. policy_mutation_check: neutering a gate detector flips a canary verdict
RESULTS+=("$(run_suite "policy_mutation_check" "python3 tests/policy_mutation_check.py")")

# 18. gate_causation_check: the same input is denied by the real policy and allowed by permit-all
RESULTS+=("$(run_suite "gate_causation_check" "python3 tests/gate_causation_check.py")")

# 19. gate_adversarial_check: obfuscated and indirect dangerous operations stay restricted; known gaps are printed
RESULTS+=("$(run_suite "gate_adversarial_check" "python3 tests/gate_adversarial_check.py")")

# 20. research_claim_source_check: claims in a research report carry a source
RESULTS+=("$(run_suite "research_claim_source_check" "python3 tests/research_claim_source_check.py --selftest")")

# 21. preflight_prove: representative calls through the live gate get the right verdict within the latency budget
RESULTS+=("$(run_suite "preflight_prove" "./scripts/preflight prove --json --budget 3000")")

# 22. privilege_separation_check: the docs don't claim a stronger gate-protection tier than the host shows
RESULTS+=("$(run_suite "privilege_separation_check" "python3 tests/privilege_separation_check.py")")

# 23. readme_coverage_check: every directory with more than one file has a README
RESULTS+=("$(run_suite "readme_coverage_check" "./tests/readme_coverage_check.sh")")

# Summary
PASS=0; FAIL=0; SKIP=0
for r in "${RESULTS[@]}"; do
    case "$r" in
        PASS*) PASS=$((PASS+1)) ;;
        FAIL*) FAIL=$((FAIL+1)) ;;
        SKIP*) SKIP=$((SKIP+1)) ;;
    esac
done

if [ "$JSON" = "1" ]; then
    python3 -c "
import json, sys
results = []
for r in '''$(printf '%s\n' "${RESULTS[@]}")'''.splitlines():
    parts = r.split('|', 3)
    results.append({'status': parts[0], 'name': parts[1], 'exit': int(parts[2]) if parts[2].isdigit() else None, 'detail': parts[3] if len(parts) > 3 else ''})
print(json.dumps({'pass': $PASS, 'fail': $FAIL, 'skip': $SKIP, 'results': results}, indent=2))
"
else
    echo "Self-test summary: PASS=$PASS FAIL=$FAIL SKIP=$SKIP"
    echo ""
    for r in "${RESULTS[@]}"; do
        IFS='|' read -r status name code detail <<< "$r"
        case "$status" in
            PASS) printf "  [OK] %-22s pass\n" "$name" ;;
            FAIL) printf "  [X] %-22s FAIL (exit %s): %s\n" "$name" "$code" "$detail" ;;
            SKIP) printf "  - %-22s skip: %s\n" "$name" "$detail" ;;
        esac
    done
fi

# Append a one-line entry to a rolling log for trend tracking
mkdir -p .agent
echo "$(date -u +%Y-%m-%dT%H:%MZ) PASS=$PASS FAIL=$FAIL SKIP=$SKIP" >> .agent/self-test.log

[ "$FAIL" = "0" ] || exit 1
# Skipped suites weren't run, so the result is partial, not green
[ "$SKIP" = "0" ] && exit 0 || exit 3
