#!/usr/bin/env bash
# upstream-entry-from-intake.sh - Generate a draft UPSTREAM.md entry from a
# /codex:intake G0 intake-record.json
#
# Implements the G5 "Doctrine + Policy" gate of the capability-intake pipeline
# per skills/codex-intake/SKILL.md. Pre-fills the 5-Q METHODOLOGY schema's
# audit-trail row from the intake record (URL, commit hash, license, files,
# deps), leaves the five methodology answers as <fill in> placeholders for
# the human to complete
#
# Usage:
#   ./scripts/governance/upstream-entry-from-intake.sh <intake-dir>
#   (where intake-dir is .agent/intake/<TS>-<slug>/ produced by /codex:intake)
#
# Output: prints the draft entry to stdout. Caller is expected to redirect
# into UPSTREAM.md only after the human fills the 5-Q answers
set -uo pipefail

INTAKE_DIR="${1:-}"
if [ -z "$INTAKE_DIR" ] || [ ! -d "$INTAKE_DIR" ]; then
    echo "usage: $0 <intake-dir>" >&2
    echo "   (run /codex:intake first; intake-dir is .agent/intake/<TS>-<slug>/)" >&2
    exit 2
fi

RECORD="$INTAKE_DIR/intake-record.json"
PROVENANCE="$INTAKE_DIR/provenance.json"
DECISION="$INTAKE_DIR/decision.json"

if [ ! -f "$RECORD" ]; then
    echo "missing intake record: $RECORD" >&2
    exit 2
fi

# Extract fields with jq fallback to python
get_field() {
    local file="$1" field="$2"
    if command -v jq >/dev/null 2>&1; then
        jq -r --arg f "$field" '.[$f] // ""' "$file" 2>/dev/null
    else
        python3 -c "
import json, sys
try:
    print(json.load(open('$file')).get('$field', ''))
except Exception:
    print('')
" 2>/dev/null
    fi
}

URL="$(get_field "$RECORD" source_url)"
RESOLVED="$(get_field "$RECORD" resolved_canonical_url)"
COMMIT="$(get_field "$RECORD" commit_hash)"
TS="$(get_field "$RECORD" timestamp)"

LICENSE="(unknown)"
[ -f "$PROVENANCE" ] && LICENSE="$(get_field "$PROVENANCE" license)"

DECISION_VAL="(unknown)"
[ -f "$DECISION" ] && DECISION_VAL="$(get_field "$DECISION" recommendation)"

NOW_DAY="$(date -u +%Y-%m-%d)"
NOW_TIME="$(date -u +%H:%M)"
now_time="$NOW_TIME"
EXPIRY="$(date -u -d "+90 days" +%Y-%m-%d 2>/dev/null || date -u -v+90d +%Y-%m-%d 2>/dev/null || echo "+90d")"

# Compute a one-line basename for the section header
BASENAME="$(echo "${RESOLVED:-$URL}" | sed -E 's|^https?://||;s|/$||;s|.*/||')"

INTAKE_REL="${INTAKE_DIR#$PWD/}"
cat <<ENTRY
### ${now_time} UTC - ${BASENAME}

**Source**:          ${URL}
**Pinned to**:       ${COMMIT:-(no commit hash captured at G0)}
**License**:         ${LICENSE}
**Files vendored**:  <list paths under this repo>
**Renewal trigger**: <CVE on dep | upstream maintainer change | quarterly | etc.>
**Expiry**:          ${EXPIRY}

# methodology

1. **What story does this tool tell?**
   <fill in: one paragraph - architectural narrative, the problem it solves, why it exists, what worldview it assumes>

2. **What sequence does it embed?**
   <fill in: numbered list - the operational sequence the tool enforces or assumes>

3. **What conditions / triggers does it encode?**
   <fill in: list - the rules / constraints / triggers baked into its logic>

4. **Adopt-as-is / improve / contribute - which?**
   <fill in: one of the three with a one-paragraph justification>

5. **What changes in our methodology/ tree as a result?**
   <fill in: list - which docs in methodology/ get updated; if nothing, the intake was either trivial or under-examined>

# audit trail

- Provenance check (G1): see ${INTAKE_REL}/provenance.json
- Source / supply-chain check (G2): see ${INTAKE_REL}/source-audit.md
- Behavior validation (G3): see ${INTAKE_REL}/sandbox-transcript.log
- Intake decision (G4): ${DECISION_VAL}
- Approving human: <name>
- Approving commit: <hash after the human fills the 5-Q above>

---
ENTRY
