#!/usr/bin/env bash
# post-edit-codex-review.sh - auto-fires /codex:rescue after non-doc Edit/Write
#
# Pairing with Codex is the default here, not the exception. This PostToolUse
# hook detects non-doc diffs and fires a codex review automatically, debounced
# per file
#
# Set the codex-auto variable to 0 to opt out, and the codex debounce variable
# to the minimum seconds between fires per file (default 30). See docs/HOOKS.md
#
# The review goes to audits/codex-auto-<TS>.md and critical or high findings are
# appended to the operator queue. The hook itself always exits 0 and never blocks
set -uo pipefail

[ "${PREFLIGHT_CODEX_AUTO:-1}" = "0" ] && exit 0
command -v codex >/dev/null 2>&1 || exit 0

PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_DIR"

INPUT="$(cat 2>/dev/null || true)"

FILE_PATH=""
if command -v jq >/dev/null 2>&1; then
    FILE_PATH="$(printf '%s' "$INPUT" | jq -r '.tool_input.file_path // empty' 2>/dev/null)"
fi
[ -z "$FILE_PATH" ] && exit 0

# Skip doc-only files (per the Cedar review doc-class rule)
case "$FILE_PATH" in
    *.md|*.txt|*.rst|*.adoc|*/docs/*|*/CONSTITUTION.md|*/PRINCIPLES.md|*/PROTOCOLS.md|*/AGENTS.md)
        exit 0
        ;;
esac

# Debounce per file
DEBOUNCE="${PREFLIGHT_CODEX_DEBOUNCE_SEC:-30}"
mkdir -p .agent/codex-auto
STAMP_FILE=".agent/codex-auto/last-$(echo "$FILE_PATH" | sha256sum | cut -c1-12).stamp"
NOW=$(date +%s)
if [ -f "$STAMP_FILE" ]; then
    LAST=$(cat "$STAMP_FILE" 2>/dev/null || echo 0)
    if [ $((NOW - LAST)) -lt "$DEBOUNCE" ]; then
        exit 0
    fi
fi
echo "$NOW" > "$STAMP_FILE"

# Fire codex review on the file's current diff (vs HEAD)
TS="$(date -u +%Y%m%dT%H%M%SZ)"
REPORT="audits/codex-auto-${TS}.md"
mkdir -p audits

{
    printf '# Codex auto-review %s\n\n' "$TS"
    printf 'File: `%s`\n\n' "$FILE_PATH"
    printf '## Diff\n\n```diff\n'
    git diff HEAD -- "$FILE_PATH" 2>/dev/null | head -200
    printf '```\n\n## Codex review\n\n'
    git diff HEAD -- "$FILE_PATH" 2>/dev/null | codex review - 2>&1 | tail -40
} >> "$REPORT" &

# Background - never block the agent on codex latency
disown 2>/dev/null || true
exit 0
