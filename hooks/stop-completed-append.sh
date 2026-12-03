#!/usr/bin/env bash
# stop-completed-append.sh - Stop hook companion to stop-continuation-contract.sh
#
# When the agent satisfies the Continuation Contract on a non-trivial task
# (per methodology/PROTOCOLS.md), append a structured entry to project-root
# COMPLETED.md so finished work has a semi-verbose audit trail
#
# Triggers ONLY when:
#   - The transcript shows a 6-field Continuation Contract present in the
#     last assistant message (not the trivial fast-path)
#   - COMPLETED.md exists at project root
#   - The completed-log disable variable isn't set to 1
#
# Idempotent: dedupes by transcript-message hash so re-runs of the same
# stop event don't double-append
#
# This is the append half of the Stop hook pair. The contract enforcement
# half lives in stop-continuation-contract.sh
set -uo pipefail

INPUT="$(cat 2>/dev/null || true)"

[ "${COMPLETED_LOG_DISABLE:-0}" = "1" ] && exit 0

# Parse stdin JSON
extract() {
    local field="$1"
    if command -v jq >/dev/null 2>&1; then
        printf '%s' "$INPUT" | jq -r --arg f "$field" '.[$f] // ""' 2>/dev/null
    else
        printf '%s' "$INPUT" | python3 -c "
import json, sys
try:
    print(json.loads(sys.stdin.read() or '{}').get('$field', '') or '')
except Exception:
    print('')
" 2>/dev/null
    fi
}

SESSION_ID="$(extract session_id)"
TRANSCRIPT="$(extract transcript_path)"
STOP_ACTIVE="$(extract stop_hook_active)"

# Avoid loop
[ "$STOP_ACTIVE" = "true" ] && exit 0

# Find project root
PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
COMPLETED="$PROJECT_DIR/COMPLETED.md"

# Only append if COMPLETED.md exists (don't bootstrap one - that's the
# scaffolder's job, not the hook's job)
[ ! -f "$COMPLETED" ] && exit 0

# Read the last assistant message from the transcript and check for
# Continuation Contract presence
[ ! -f "$TRANSCRIPT" ] && exit 0

# Use python for parsing - transcripts are JSONL with assistant/user messages
HOOK_CHECK="$(python3 - <<PY 2>/dev/null
import json, sys, hashlib, re

transcript_path = "$TRANSCRIPT"
session_id = "$SESSION_ID"

try:
    with open(transcript_path) as f:
        lines = f.readlines()
except Exception:
    sys.exit(0)

# Find the last assistant message
last_assistant = None
for line in reversed(lines):
    try:
        rec = json.loads(line)
    except Exception:
        continue
    role = rec.get("role") or rec.get("message", {}).get("role")
    if role == "assistant":
        content = rec.get("content") or rec.get("message", {}).get("content")
        if isinstance(content, list):
            text_parts = [c.get("text", "") for c in content if isinstance(c, dict) and c.get("type") == "text"]
            last_assistant = "\n".join(text_parts)
        elif isinstance(content, str):
            last_assistant = content
        break

if not last_assistant:
    sys.exit(0)

# Check for Continuation Contract markers (must have all 6 fields)
required = ["Goal:", "Evidence gathered:", "Next warranted action:",
            "Did I take it", "Stop condition met:", "Residual risks"]
if not all(m in last_assistant for m in required):
    # Could be trivial fast-path
    if not re.search(r"Contract:\s*trivial", last_assistant, re.I):
        sys.exit(0)
    # Trivial - don't append (COMPLETED.md is for non-trivial)
    sys.exit(0)

# Extract Goal field as the entry title
goal_match = re.search(r"Goal:\s*(.+?)(?:\n|$)", last_assistant)
title = goal_match.group(1).strip()[:80] if goal_match else "completed work"

# Hash the message to dedupe
msg_hash = hashlib.sha256(last_assistant.encode()).hexdigest()[:12]

# Check if already appended (look for the hash marker in COMPLETED.md)
try:
    with open("$COMPLETED") as f:
        if f"<!-- hash:{msg_hash} -->" in f.read():
            sys.exit(0)
except Exception:
    pass

# Build entry
import datetime
now = datetime.datetime.now()
day = now.strftime("%Y-%m-%d")
hhmm = now.strftime("%H:%M")
zone = datetime.datetime.now().astimezone().strftime("%Z") or "UTC"

# Pull Evidence + Next + Residual blocks for the entry body
def grab(label):
    m = re.search(rf"{label}:\s*(.+?)(?=\n\w+:|\n```|\Z)", last_assistant, re.S)
    return m.group(1).strip() if m else ""

evidence = grab("Evidence gathered")[:300]
residual = grab("Residual risks")[:200]

entry = f"""<!-- hash:{msg_hash} -->
### {hhmm} {zone} - {title}

**What**: {title}

**Why it matters**: {evidence}

**Artifacts**: session {session_id[:8] if session_id else "unknown"}; residual: {residual}

---
"""

# Insert under today's day header (or create it)
with open("$COMPLETED") as f:
    text = f.read()

day_header = f"## {day}"
if day_header in text:
    text = text.replace(day_header, day_header + "\n\n" + entry, 1)
else:
    # Find first day header and insert above
    first_day = re.search(r"^## \d{4}-\d{2}-\d{2}", text, re.M)
    if first_day:
        text = text[:first_day.start()] + day_header + "\n\n" + entry + "\n" + text[first_day.start():]
    else:
        text = text.rstrip() + "\n\n" + day_header + "\n\n" + entry

with open("$COMPLETED", "w") as f:
    f.write(text)

print("appended")
PY
)"

# Hook always exits 0 - never block the stop event
exit 0
