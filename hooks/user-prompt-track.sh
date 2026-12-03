#!/usr/bin/env bash
# user-prompt-track.sh - Claude Code UserPromptSubmit hook
#
# Appends each user prompt verbatim (profanity stripped) to the session log
# with a brief sentiment tag. Truncated to 200 chars. Set the prompt-log
# disable variable to 1 to opt out per shell
#
# Exit 0 always - hook failure mustn't block prompt processing
set -uo pipefail

[ "${PROMPT_LOG_DISABLE:-0}" = "1" ] && exit 0

INPUT="$(cat 2>/dev/null || true)"

extract_field() {
    local field="$1"
    if command -v jq >/dev/null 2>&1; then
        printf '%s' "$INPUT" | jq -r --arg f "$field" '.[$f] // ""' 2>/dev/null
    else
        printf '%s' "$INPUT" | python3 -c "
import json, sys
try:
    d = json.loads(sys.stdin.read() or '{}')
    print(d.get('$field', '') or '')
except Exception:
    print('')
" 2>/dev/null
    fi
}

PROMPT="$(extract_field prompt)"
SESSION_ID="$(extract_field session_id)"
CWD="$(extract_field cwd)"

[ -z "$PROMPT" ] && exit 0

if [ -n "$CWD" ] && [ -d "$CWD" ]; then
    cd "$CWD" 2>/dev/null || true
fi

PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_DIR" 2>/dev/null || exit 0

LOG="SESSION_LOG.md"

profanity_strip() {
    python3 - <<PY
import re, sys
text = """$1"""
patterns = [
    r"\bf+u+c+k+(?:ing|ed|er|ers|s)?\b",
    r"\bs+h+i+t+(?:ty|s|ting)?\b",
    r"\ba+s+s+h+o+l+e+s?\b",
    r"\bb+i+t+c+h+(?:es|ing|y)?\b",
    r"\bd+a+m+n+(?:ed|it)?\b",
    r"\bc+u+n+t+s?\b",
    r"\bb+a+s+t+a+r+d+s?\b",
]
for p in patterns:
    text = re.sub(p, "[edited]", text, flags=re.I)
print(text, end="")
PY
}

CLEAN="$(profanity_strip "$PROMPT")"
CLEAN="$(printf '%s' "$CLEAN" | tr '\n' ' ' | sed 's/  */ /g')"

if [ "${#CLEAN}" -gt 200 ]; then
    CLEAN="$(printf '%s' "$CLEAN" | cut -c1-200)..."
fi

SENTIMENT="$(python3 - "$PROMPT" <<'PY'
import re, sys
text = sys.argv[1].lower()
checks = [
    ("blocked",   r"\b(blocked|can't|cannot|stuck|failing|error|can you|how do)\b"),
    ("critical",  r"\b(no|wrong|stop|don't|actually|instead|redo|fix|broken)\b"),
    ("positive",  r"\b(yes|great|perfect|thanks|go|ship it|approved|lgtm|love)\b"),
    ("directive", r"\b(implement|create|add|write|make|build|do)\b"),
]
for label, pat in checks:
    if re.search(pat, text):
        print(label)
        sys.exit(0)
print("neutral")
PY
)"

TODAY="$(date +%Y-%m-%d)"
HHMM="$(date +%H:%M)"
ZONE="$(date +%Z)"

if [ ! -f "$LOG" ]; then
    {
    printf '%s\n' '# SESSION LOG' ''
    cat <<'EOF'
Lightweight per-turn log. One line per meaningful turn. The point is a scannable trace of what the agent did across a session, not a transcript.

Distinct from `STATUS.md` (the post-work state report) and `WORKING_ON.md` (current activity). The session log is the *history* of how a session unfolded - useful for debugging agent behavior, recovering from a derailed session, and building intuition for what work patterns repeat.

Appended by the `UserPromptSubmit` prompt-tracker hook. Agents may also append manually for off-prompt actions worth recording.

## Format

```
- HH:MM ZONE [sentiment] <prompt>
```

EOF
    } > "$LOG"
fi

ENTRY="- ${HHMM} ${ZONE} [${SENTIMENT}] ${CLEAN}"

python3 - "$LOG" "$TODAY" "$ENTRY" <<'PY' 2>/dev/null || true
import sys, re, pathlib
log_path, today, entry = sys.argv[1:4]
p = pathlib.Path(log_path)
text = p.read_text()

day_header = f"## {today}"
new_line = entry.rstrip() + "\n"

if day_header in text:
    pattern = re.compile(r"^(" + re.escape(day_header) + r"\s*\n+)", re.M)
    new_text = pattern.sub(lambda m: m.group(1) + new_line + "\n", text, count=1)
else:
    first_day = re.search(r"^## \d{4}-\d{2}-\d{2}", text, re.M)
    section = f"{day_header}\n\n{new_line}\n"
    if first_day:
        new_text = text[:first_day.start()] + section + text[first_day.start():]
    else:
        new_text = text.rstrip() + "\n\n" + section

p.write_text(new_text)
PY

exit 0
