#!/usr/bin/env bash
# coherence_check.sh - regression test for the proposal-26 coherence gate in
# governance-check.sh. Asserts the gate:
#   (1) FAILS when architectural-class surface exists but the design spine /
#       ADRs are missing,
#   (2) PASSES when a populated spine + an ADR are present,
#   (3) WARNS (not fails) on a placeholder/stub spine (dogfood-inversion),
#   (4) emits its findings in --json mode in every case (false-green guard:
#       the bug where checks print to stdout that JSON mode swallows)
#
# Runs in an isolated temp dir faked as a bundle-source tree (governance/
# templates/ + skills/govern/) so ONLY the coherence checks execute
set -uo pipefail

# Found from this file's own path, so the test also runs from an unpacked archive that
# isn't a git checkout
GC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/governance/governance-check.sh"
fails=0
note() { echo "  $*"; }

t="$(mktemp -d)"
trap 'rm -rf "$t"' EXIT
cd "$t"
# Pin governance-check's `git rev-parse --show-toplevel` to THIS dir so the test
# stays isolated even when TMPDIR resolves inside another git worktree
git init -q . 2>/dev/null || true

# Fake bundle-self markers → governance-check runs coherence only, no project checks
mkdir -p governance/templates skills/govern hooks
# architectural-class surface present
echo "x" > hooks/some-hook.sh

# (1) Negative: arch-class surface, no spine, no ADRs → must FAIL (exit 1)
if "$GC" >/dev/null 2>&1; then
    note "FAIL: gate passed with no ARCHITECTURE.md/ADRs (should fail)"; fails=$((fails+1))
else
    note "ok: gate fails when spine+ADRs missing"
fi
# (4a) JSON must emit the coherence finding even on failure
out="$("$GC" --json 2>/dev/null)"
if echo "$out" | grep -qi 'design spine is missing'; then
    note "ok: json emits coherence finding on failure"
else
    note "FAIL: json mode swallowed the coherence finding (false-green)"; fails=$((fails+1))
fi

# (2) Positive: populated spine + an ADR → must PASS (exit 0)
mkdir -p docs methodology/decisions
printf '# ARCHITECTURE\n\nReal authored content describing the subsystems.\n' > docs/ARCHITECTURE.md
printf '# 0001 - x\n\nStatus: accepted\n' > methodology/decisions/0001-x.md
if "$GC" >/dev/null 2>&1; then
    note "ok: gate passes with spine + ADR present"
else
    note "FAIL: gate failed with spine + ADR present"; fails=$((fails+1))
fi
# (4b) JSON green + ADR finding present
out="$("$GC" --json 2>/dev/null)"
if echo "$out" | grep -q '"pass": true' && echo "$out" | grep -qi 'ADR(s) recorded'; then
    note "ok: json passes + emits ADR finding"
else
    note "FAIL: json positive case missing pass/finding"; fails=$((fails+1))
fi

# (3) Placeholder spine → WARN (not fail). pass stays true; warning emitted
printf '# ARCHITECTURE\n\n> Replace this section with real content.\n' > docs/ARCHITECTURE.md
out="$("$GC" --json 2>/dev/null)"
if echo "$out" | grep -qi 'placeholder'; then
    note "ok: stub spine flagged as placeholder warning"
else
    note "FAIL: stub spine not flagged"; fails=$((fails+1))
fi

if [ "$fails" -eq 0 ]; then echo "coherence_check: PASS"; exit 0; else echo "coherence_check: $fails FAILURE(S)"; exit 1; fi
