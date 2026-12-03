#!/usr/bin/env bash
# protect-critical-files.sh - Prevent writes to sensitive files
# Installed by claude_preflight. Runs as a PreToolUse hook on Edit/Write calls
# Note: set -e omitted intentionally - the JSON-parse fallback flow needs to
# inspect non-zero exits from jq/python without aborting the script
set -uo pipefail

# Anchored basename matches, so names like .env.example, test.key or
# public.pem-template don't match as substrings
PROTECTED_REGEXES=(
  '(^|/)\.env(\.[A-Za-z0-9_]+)?$'
  '(^|/)credentials(\.[A-Za-z0-9]+)?$'
  '(^|/)api_keys(\.[A-Za-z0-9]+)?$'
  '(^|/)secrets/'
  '(^|/)id_[a-z0-9]+$'
  '\.pem$'
  '\.key$'
)

# Path segments and basename suffixes that opt OUT of protection
EXCLUDE_SEGMENTS='(^|/)(docs|examples|tests|test|__tests__|fixtures|testdata)/'
EXCLUDE_SUFFIXES='(-example|-template|-reference|\.example|\.template|\.sample|\.dist)(\.[A-Za-z0-9]+)?$'

INPUT=$(cat)

# Extract file_path - prefer jq, fall back to python3
if command -v jq >/dev/null 2>&1; then
    FILE=$(echo "$INPUT" | jq -r '.file_path // empty' 2>/dev/null)
    PARSE_EXIT=$?
else
    FILE=$(echo "$INPUT" | python3 -c "import json,sys; print(json.load(sys.stdin).get('file_path',''))" 2>/dev/null)
    PARSE_EXIT=$?
fi

# Fail closed when JSON was provided but parsing failed. Empty stdin still
# passes, because that's how Claude Code invokes hooks for tools without a
# file_path field
if [ -n "$INPUT" ] && [ "$PARSE_EXIT" -ne 0 ]; then
    echo "[protect-critical-files] BLOCKED: JSON parse failed (fail-closed on malformed input)" >&2
    exit 2
fi

[ -z "$FILE" ] && exit 0

if [[ "$FILE" =~ $EXCLUDE_SEGMENTS ]] || [[ "$FILE" =~ $EXCLUDE_SUFFIXES ]]; then
    exit 0
fi

for pattern in "${PROTECTED_REGEXES[@]}"; do
  if [[ "$FILE" =~ $pattern ]]; then
    echo "BLOCKED: Write to protected file: $FILE" >&2
    exit 2
  fi
done
exit 0
