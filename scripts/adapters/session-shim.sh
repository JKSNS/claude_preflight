#!/usr/bin/env bash
# session-shim.sh - runtime-NEUTRAL anti-forgetting bundle emitter
#
# The coherence layer re-injects the design spine (mission · architecture ·
# doctrine · active state · constraints) at the start of every session and after
# every compaction. On Claude Code this is the SessionStart hook. This shim is the
# seam for OTHER runtimes: a runtime's session-start / context-assembly hook calls
# this and injects the output as the session's opening context. Pure delegation to
# scripts/session/compile-session-start.sh - no bundle logic here
#
# Output formats (--format):
#   text        (default) the raw bundle markdown on stdout - inject as-is
#   claude-json the Claude Code SessionStart hook envelope:
#                 {"hookSpecificOutput":{"hookEventName":"SessionStart",
#                  "additionalContext":"<bundle>"}}
#               (for a runtime that mimics Claude's hook contract.)
#
# Exit: 0 when the bundle is emitted; nonzero if the compiler is missing (the runtime should then
# fall back to pointing the agent at docs/ARCHITECTURE.md directly)
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(git -C "$HERE" rev-parse --show-toplevel 2>/dev/null)"
[ -n "$PROJECT_DIR" ] || PROJECT_DIR="$(cd "$HERE/../.." && pwd)"
COMPILER="$PROJECT_DIR/scripts/session/compile-session-start.sh"
# Run from the bundle root, not the caller's cwd: the compiler reads repo-relative
# state, so a plugin calling this from elsewhere still anchors to the project dir
cd "$PROJECT_DIR" 2>/dev/null || true

FORMAT="text"
while [ "$#" -gt 0 ]; do
    case "$1" in
        --format)  [ "$#" -ge 2 ] || { echo "session-shim: --format needs a value" >&2; exit 1; }
                   FORMAT="$2"; shift 2 ;;
        -h|--help) sed -n '2,22p' "${BASH_SOURCE[0]}"; exit 0 ;;
        *) echo "session-shim: unknown flag: $1" >&2; exit 1 ;;
    esac
done

if [ ! -x "$COMPILER" ]; then
    echo "session-shim: compile-session-start.sh not found at $COMPILER" >&2
    exit 1
fi

# Honor the compiler's exit code: a failed compiler that printed PARTIAL output
# mustn't be emitted as a successful bundle
BUNDLE="$( "$COMPILER" 2>/dev/null )"; RC=$?
if [ "$RC" -ne 0 ] || [ -z "$BUNDLE" ]; then
    echo "session-shim: bundle compiler failed (exit $RC) or produced no output" >&2
    exit 1
fi

case "$FORMAT" in
    text)
        printf '%s\n' "$BUNDLE" ;;
    claude-json)
        BUNDLE="$BUNDLE" python3 -c '
import json, os
print(json.dumps({"hookSpecificOutput": {
    "hookEventName": "SessionStart",
    "additionalContext": os.environ["BUNDLE"],
}}))' ;;
    *)
        echo "session-shim: unknown --format $FORMAT" >&2
        exit 1 ;;
esac
