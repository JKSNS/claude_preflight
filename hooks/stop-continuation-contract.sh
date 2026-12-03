#!/usr/bin/env bash
# stop-continuation-contract.sh - Claude Code Stop hook
#
# Mechanically enforces the Continuation Contract on non-trivial agent
# completions. The hook doesn't try to understand task semantics. It blocks
# stopping only when the agent has *claimed completion* ("done", "shipped",
# "finished", etc.) without either:
#   (a) the 6-field Continuation Contract block, or
#   (b) the trivial fast-path: "Contract: trivial - <action> done."
#
# Contract template (encoded in doctrine + AGENTS.md prose elsewhere):
#   Goal:
#   Evidence gathered:
#   Next warranted action:
#   Did I take it? If not, why not?
#   Stop condition met:
#   Residual risks / handoff:
#
# When the contract is missing on a completion claim, the hook returns
# {"decision":"block","reason":"..."} so Claude receives feedback and continues
# (Stop hook "block" surfaces the reason and resumes the loop - it doesn't
# halt the agent)
#
# Safety invariants:
#   - stop_hook_active=true → exit 0 silently (never re-block in a stop loop)
#   - Contract-disable variable set to 1 → exit 0 silently
#   - All errors → exit 0 (fail open; never block on hook bug)
#   - No completion-claim words in last assistant turn → exit 0 (allow stop)

set -uo pipefail

# Fail-open trap: any unexpected exit path becomes exit 0
trap 'exit 0' ERR

INPUT="$(cat 2>/dev/null || true)"

# Honor disable env var
if [ "${CONTINUATION_CONTRACT_DISABLE:-0}" = "1" ]; then
    exit 0
fi

extract_field() {
    local field="$1"
    if command -v jq >/dev/null 2>&1; then
        printf '%s' "$INPUT" | jq -r --arg f "$field" '.[$f] // ""' 2>/dev/null
    else
        printf '%s' "$INPUT" | python3 -c "
import json, sys
try:
    d = json.loads(sys.stdin.read() or '{}')
    v = d.get('$field', '')
    print('' if v is None else v)
except Exception:
    print('')
" 2>/dev/null
    fi
}

STOP_HOOK_ACTIVE="$(extract_field stop_hook_active)"
TRANSCRIPT_PATH="$(extract_field transcript_path)"

# If we're already in a stop loop, don't re-block - would infinite-loop
case "$STOP_HOOK_ACTIVE" in
    true|True|1) exit 0 ;;
esac

# Locate the last assistant message in the transcript
# Claude Code writes JSONL transcripts; each line is a record with a "role"
# field (or nested "message.role"). We tolerate either layout, plus the
# fallback of treating the file as plain text (used in the local test cases)
LAST_TEXT=""
if [ -n "$TRANSCRIPT_PATH" ] && [ -f "$TRANSCRIPT_PATH" ]; then
    if command -v python3 >/dev/null 2>&1; then
        LAST_TEXT="$(TRANSCRIPT_PATH="$TRANSCRIPT_PATH" python3 - <<'PY' 2>/dev/null || true
import json, os, sys
path = os.environ.get('TRANSCRIPT_PATH', '')
last = ''
try:
    with open(path, 'r', errors='replace') as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
            except Exception:
                # Plain-text transcript fallback - keep accumulating last line
                last = line
                continue
            # Find role + text content across plausible shapes
            role = rec.get('role') or (rec.get('message', {}) or {}).get('role') or rec.get('type', '')
            if role != 'assistant':
                continue
            content = rec.get('content')
            if content is None:
                content = (rec.get('message', {}) or {}).get('content')
            text = ''
            if isinstance(content, str):
                text = content
            elif isinstance(content, list):
                parts = []
                for part in content:
                    if isinstance(part, dict):
                        if part.get('type') == 'text' and isinstance(part.get('text'), str):
                            parts.append(part['text'])
                        elif isinstance(part.get('text'), str):
                            parts.append(part['text'])
                text = '\n'.join(parts)
            if text:
                last = text
except Exception:
    pass
sys.stdout.write(last)
PY
)"
    fi
    # Plain-text fallback if python yielded nothing (covers the local test
    # cases that write raw text to the transcript path)
    if [ -z "$LAST_TEXT" ]; then
        LAST_TEXT="$(cat "$TRANSCRIPT_PATH" 2>/dev/null || true)"
    fi
fi

# No transcript content → nothing to police, allow stop
if [ -z "$LAST_TEXT" ]; then
    exit 0
fi

# Lowercase copy for case-insensitive matching
LOWER="$(printf '%s' "$LAST_TEXT" | tr '[:upper:]' '[:lower:]')"

# Completion-claim detector. Word-boundary-ish (surrounding non-word chars or
# string edges) so we don't catch "redone" / "fishing" / etc
has_completion_claim() {
    printf '%s' "$LOWER" | grep -Eq '(^|[^[:alnum:]_])(done|completed|complete|shipped|finished|ready|all set)([^[:alnum:]_]|$)'
}

# Trivial fast-path detector
has_trivial_contract() {
    printf '%s' "$LOWER" | grep -Eq 'contract:[[:space:]]*trivial' \
        && printf '%s' "$LOWER" | grep -Eq '(done|complete|completed|shipped|finished)'
}

# Full 6-field contract detector - all six labels must appear
has_full_contract() {
    printf '%s' "$LOWER" | grep -q 'goal:' \
        && printf '%s' "$LOWER" | grep -q 'evidence gathered:' \
        && printf '%s' "$LOWER" | grep -q 'next warranted action:' \
        && printf '%s' "$LOWER" | grep -Eq 'did i take it' \
        && printf '%s' "$LOWER" | grep -q 'stop condition met:' \
        && printf '%s' "$LOWER" | grep -Eq 'residual risks?'
}

# If no completion claim, nothing to enforce
if ! has_completion_claim; then
    exit 0
fi

# If contract present in either form, allow stop
if has_full_contract || has_trivial_contract; then
    exit 0
fi

# Completion claimed without contract → surface block + reason. Claude Code
# will deliver the reason to the model and continue the loop
REASON="Stop hook: Continuation Contract missing. Either add the 6-field contract (Goal / Evidence gathered / Next warranted action / Did I take it? / Stop condition met / Residual risks) OR add 'Contract: trivial - <action> done.' for the fast-path. See methodology/PROTOCOLS.md."

if command -v jq >/dev/null 2>&1; then
    jq -n --arg r "$REASON" '{decision:"block", reason:$r}'
else
    REASON="$REASON" python3 -c "
import json, os
print(json.dumps({'decision':'block','reason':os.environ['REASON']}))
" 2>/dev/null || printf '{"decision":"block","reason":"%s"}\n' "$REASON"
fi

exit 0
