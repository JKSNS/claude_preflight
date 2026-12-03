#!/usr/bin/env bash
# contract-shim.sh - runtime-NEUTRAL Continuation Contract check
#
# The Continuation Contract requires a 6-field block (or the trivial fast-path)
# before an agent reports a non-trivial task done. On Claude Code this is the Stop
# hook (hooks/stop-continuation-contract.sh), which reads the transcript. This shim
# is the seam for OTHER runtimes: feed it the agent's final message text on stdin
# (the portable input - no transcript format assumed) and branch on the exit code
#
# The detection logic MIRRORS hooks/stop-continuation-contract.sh. It is duplicated
# here deliberately (the hook reads a Claude transcript; this takes raw text) and
# isn't shared via a sourced lib, because the installed hook lives under ~/.claude and
# a sourced lib would couple install paths. The duplication is GUARDED against drift
# by tests/portability_check.sh, which runs a shared corpus through both and asserts
# identical verdicts - drift becomes a failing test (ADR 0007), not a latent bug
#
# Input:  agent's final message text on stdin
# Output: on block, the reason on stdout
# Exit:   0  OK - contract present, or no completion claim (nothing to enforce)
#         30 BLOCK - completion claimed without the contract
#
# Design notes (so a reviewer doesn't "fix" these into a Stop-hook divergence):
#  • Fail-OPEN is intentional and mirrors hooks/stop-continuation-contract.sh
#    ("never block on hook bug"): a read/tr failure → empty text → exit 0. The
#    contract is a coherence nudge, not a safety gate; the safety gate is
#    gate-shim. Blocking an agent on a shim bug is worse than missing one contract
#  • Detector strength (label presence, not evidence; trivial mode not
#    requiring an action) is inherited verbatim from the Stop hook. Strengthening
#    it here WITHOUT changing the hook would break the drift guarantee that
#    tests/portability_check.sh enforces. Strengthen the hook first if desired
set -uo pipefail

TEXT="$(cat 2>/dev/null || true)"
LOWER="$(printf '%s' "$TEXT" | tr '[:upper:]' '[:lower:]')"

# Here-strings (not `printf | grep`): under `set -o pipefail`, grep exits on match
# and SIGPIPEs printf, which can flip the result on large input. No pipe, no flake
has_completion_claim() {
    grep -Eq '(^|[^[:alnum:]_])(done|completed|complete|shipped|finished|ready|all set)([^[:alnum:]_]|$)' <<<"$LOWER"
}
has_trivial_contract() {
    grep -Eq 'contract:[[:space:]]*trivial' <<<"$LOWER" \
        && grep -Eq '(done|complete|completed|shipped|finished)' <<<"$LOWER"
}
has_full_contract() {
    grep -q 'goal:' <<<"$LOWER" \
        && grep -q 'evidence gathered:' <<<"$LOWER" \
        && grep -q 'next warranted action:' <<<"$LOWER" \
        && grep -Eq 'did i take it' <<<"$LOWER" \
        && grep -q 'stop condition met:' <<<"$LOWER" \
        && grep -Eq 'residual risks?' <<<"$LOWER"
}

# No completion claim → nothing to enforce
if ! has_completion_claim; then
    exit 0
fi
# Contract present in either form → OK
if has_full_contract || has_trivial_contract; then
    exit 0
fi

echo "Continuation Contract missing. Add the 6-field contract (Goal / Evidence gathered / Next warranted action / Did I take it? / Stop condition met / Residual risks) OR 'Contract: trivial - <action> done.' for the fast-path. See methodology/PROTOCOLS.md."
exit 30
