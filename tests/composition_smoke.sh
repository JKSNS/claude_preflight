#!/usr/bin/env bash
# composition_smoke.sh - multi-artifact orchestration-drift test
#
# Shared state across .agent/, memory, graph, bundle and refresh is the
# highest remaining risk after the install_smoke_onboarding pass. Single feature works; the system may
# lie when two features update overlapping runtime artifacts in different
# orders
#
# Minimum recipe: one temp installed repo + one scenario ID
# Exercise outcome-ledger + failure-replay + refresh + bundle + graphify
# Assert no crash + entries persist + refresh doesn't delete/duplicate +
# bundle includes/excludes them per documented rule + graph references
# same canonical IDs
#
# Runs in the repo checkout directly (this repo IS a target
# for itself - has all opt-in features installed). Exit 0 if green

set -uo pipefail

SOURCE="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$SOURCE"

# Scenario ID: one canonical string used as a tag across all artifacts, and
# every artifact has to preserve it
SCENARIO_ID="composition-smoke-$(date -u +%Y%m%d%H%M%S)"
SCENARIO_LABEL="composition smoke test [$SCENARIO_ID]"

FAIL=0; PASS=0
ok()   { PASS=$((PASS+1)); echo "  [PASS] $*"; }
fail() { FAIL=$((FAIL+1)); echo "  [FAIL] $*"; }
log()  { echo ""; echo "=== $* ==="; }

# Capture pre-state for drift comparison
log "Phase 0: pre-state snapshot"
PRE_AGENT_FILES="$(find .agent -maxdepth 2 -type f 2>/dev/null | sort)"
PRE_MEMORY_FILES="$(find memory -type f 2>/dev/null | sort)"
PRE_OUTCOME_LINES="$(wc -l < .agent/outcomes.jsonl 2>/dev/null || echo 0)"
PRE_FAILURE_LINES="$(wc -l < memory/failures.md 2>/dev/null || echo 0)"
ok "snapshot: outcomes=$PRE_OUTCOME_LINES failures=$PRE_FAILURE_LINES"

# Phase 1: outcome-ledger quick capture
log "Phase 1: outcome-ledger quick"
if [ ! -x scripts/extras/outcome-ledger.sh ]; then
    fail "outcome-ledger.sh not installed"
else
    DECISION_ID="$(./scripts/extras/outcome-ledger.sh quick "$SCENARIO_LABEL" composition 2>/dev/null)"
    [ -n "$DECISION_ID" ] && ok "outcome captured: $DECISION_ID" || fail "no DECISION_ID returned"
    # Verify scenario tag in ledger
    if grep -q "$SCENARIO_ID" .agent/outcomes.jsonl 2>/dev/null; then
        ok "scenario tag present in outcomes.jsonl"
    else
        fail "scenario tag missing from outcomes.jsonl"
    fi
fi

# Phase 2: failure-replay capture (different artifact, same scenario tag)
log "Phase 2: failure-replay capture with same scenario tag"
if [ ! -x scripts/extras/failure-replay.sh ]; then
    fail "failure-replay.sh not installed"
else
    if ./scripts/extras/failure-replay.sh capture "$SCENARIO_LABEL" "test root cause for $SCENARIO_ID" "test lesson for $SCENARIO_ID" >/dev/null 2>&1; then
        ok "failure captured"
    else
        fail "failure-replay capture crashed"
    fi
    if grep -q "$SCENARIO_ID" memory/failures.md 2>/dev/null; then
        ok "scenario tag present in failures.md"
    else
        fail "scenario tag missing from failures.md"
    fi
fi

# Phase 3: preflight --refresh - mustn't delete/duplicate either entry
log "Phase 3: preflight --refresh (must preserve both ledger entries)"
if ./scripts/lifecycle/preflight.sh --refresh >/tmp/comp-refresh.log 2>&1; then
    ok "refresh did not crash"
else
    fail "refresh crashed"
fi

# Verify entries preserved
POST_OUTCOME_LINES="$(wc -l < .agent/outcomes.jsonl 2>/dev/null || echo 0)"
POST_FAILURE_LINES="$(wc -l < memory/failures.md 2>/dev/null || echo 0)"
if [ "$POST_OUTCOME_LINES" -ge "$((PRE_OUTCOME_LINES + 1))" ]; then
    ok "outcomes.jsonl grew by ≥1 line (pre=$PRE_OUTCOME_LINES post=$POST_OUTCOME_LINES)"
else
    fail "outcomes.jsonl lost lines (pre=$PRE_OUTCOME_LINES post=$POST_OUTCOME_LINES)"
fi
if grep -c "$SCENARIO_ID" .agent/outcomes.jsonl 2>/dev/null | head -1 | grep -q "^1$"; then
    ok "scenario tag appears EXACTLY once in outcomes (no duplication)"
else
    fail "scenario tag duplicated or lost in outcomes"
fi
# Count failure ENTRY headers (## TIMESTAMP - ... SCENARIO_ID), not bare substring
# matches (the entry mentions the ID 3 times: header + root_cause + lesson)
FAILURE_ENTRY_COUNT=$(grep -cE "^## [0-9].*$SCENARIO_ID" memory/failures.md 2>/dev/null || echo 0)
if [ "$FAILURE_ENTRY_COUNT" = "1" ]; then
    ok "scenario tag appears EXACTLY in one failure entry (no duplication)"
else
    fail "scenario tag in $FAILURE_ENTRY_COUNT failure entries (expected 1)"
fi

# Phase 4: bundle generation - assert documented rule
log "Phase 4: bundle reflects state (refresh report present)"
BUNDLE="$(./scripts/session/compile-session-start.sh 2>/dev/null)"
# Documented rule: the bundle's Section 3 "Active state" surfaces recent COMPLETED + WORKING_ON
# It does NOT (intentionally) embed every outcome/failure entry - those go through Section 4
# (memory index) for failures + aren't embedded for outcomes. So we assert:
#   - bundle did NOT crash
#   - bundle stayed within size budget
#   - bundle doesn't silently grow by ~scenario_id (would mean leakage)
BUNDLE_BYTES=$(printf '%s' "$BUNDLE" | wc -c)
if [ "$BUNDLE_BYTES" -gt 3000 ]; then
    ok "bundle non-trivial ($BUNDLE_BYTES bytes)"
else
    fail "bundle too small ($BUNDLE_BYTES bytes)"
fi
if [ "$BUNDLE_BYTES" -lt 60000 ]; then
    ok "bundle within 15K-token budget ($BUNDLE_BYTES bytes)"
else
    fail "bundle exceeded 15K-token budget"
fi
# Documented exclusion: scenario_id should NOT bleed into bundle (would be over-injection)
if ! printf '%s' "$BUNDLE" | grep -q "$SCENARIO_ID"; then
    ok "scenario tag NOT leaked into bundle (documented exclusion)"
else
    fail "scenario tag leaked into bundle - outcome/failure entries should not embed"
fi

# Phase 5: graphify - must complete without disturbing ledgers
log "Phase 5: graphify update . (must not touch .agent/ ledgers)"
if command -v graphify >/dev/null 2>&1; then
    if graphify update . >/tmp/comp-graphify.log 2>&1; then
        ok "graphify update ran"
    else
        fail "graphify update crashed"
    fi
else
    fail "graphify not on PATH (skipping check)"
fi
# Re-verify both ledgers post-graphify
if grep -c "$SCENARIO_ID" .agent/outcomes.jsonl 2>/dev/null | head -1 | grep -q "^1$"; then
    ok "outcomes.jsonl still has exactly one $SCENARIO_ID after graphify"
else
    fail "outcomes.jsonl tampered by graphify"
fi
FAILURE_ENTRY_COUNT_POST=$(grep -cE "^## [0-9].*$SCENARIO_ID" memory/failures.md 2>/dev/null || echo 0)
if [ "$FAILURE_ENTRY_COUNT_POST" = "1" ]; then
    ok "failures.md still has exactly one entry for $SCENARIO_ID after graphify"
else
    fail "failures.md tampered by graphify (entries=$FAILURE_ENTRY_COUNT_POST)"
fi

# Phase 6: file count stability (allowed: refresh report + graphify outputs)
log "Phase 6: file-count drift bounds"
POST_AGENT_FILES="$(find .agent -maxdepth 2 -type f 2>/dev/null | sort)"
PRE_COUNT=$(printf '%s\n' "$PRE_AGENT_FILES" | wc -l)
POST_COUNT=$(printf '%s\n' "$POST_AGENT_FILES" | wc -l)
DELTA=$((POST_COUNT - PRE_COUNT))
# Allowed: refresh-*.md (1-2), self-test.log entries (no new files), outcomes.jsonl grew but file count same
if [ "$DELTA" -le 3 ]; then
    ok ".agent/ file count delta within bounds (pre=$PRE_COUNT post=$POST_COUNT delta=$DELTA, allowed ≤3)"
else
    fail ".agent/ file count delta TOO LARGE (pre=$PRE_COUNT post=$POST_COUNT delta=$DELTA)"
fi

# Phase 7: cleanup the test scenario (don't pollute long-lived ledgers)
log "Phase 7: scenario cleanup"
# Remove the outcome line we added
python3 -c "
import json
lines = open('.agent/outcomes.jsonl').readlines()
keep = []
removed = 0
for l in lines:
    try: e = json.loads(l)
    except: keep.append(l); continue
    if '$SCENARIO_ID' in (e.get('what','') or e.get('predicted_outcome','')):
        removed += 1
    else:
        keep.append(l)
open('.agent/outcomes.jsonl', 'w').writelines(keep)
print(f'removed {removed} outcome entr(y/ies)')
"
# Remove the failure entry (strip the block from the markdown)
python3 -c "
import re
with open('memory/failures.md') as f: content = f.read()
# Match the whole entry, from its heading with the scenario id to the next heading or the end
pattern = r'## [^\n]*$SCENARIO_ID[^\n]*\n(.*?)(?=\n## |\Z)'
new, n = re.subn(pattern, '', content, flags=re.S)
open('memory/failures.md', 'w').write(new)
print(f'removed {n} failure entr(y/ies)')
"
ok "scenario cleanup complete"

echo ""
echo "================================================================"
echo "COMPOSITION SMOKE: PASS=$PASS  FAIL=$FAIL"
echo "Scenario ID: $SCENARIO_ID"
echo "================================================================"

[ "$FAIL" -eq 0 ] && exit 0 || exit 1
