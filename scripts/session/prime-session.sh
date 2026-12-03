#!/usr/bin/env bash
# prime-session.sh - Manual session priming
#
# Same logic as the SessionStart hook, callable by an agent when the gate
# fires "no priming marker for this session" - e.g. when the bundle was
# installed mid-session and SessionStart never had a chance to run
#
# Reads the Claude session id from the environment; falls back to a placeholder
# so the marker is still written
set -uo pipefail

PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
HOOK="$PROJECT_DIR/hooks/session-start-prime.sh"

if [ ! -x "$HOOK" ]; then
    echo "prime-session: hook not found at $HOOK" >&2
    exit 1
fi

SESSION_ID="${CLAUDE_SESSION_ID:-manual-$(date +%s)}"
SOURCE="${1:-startup}"

printf '{"session_id":"%s","source":"%s","cwd":"%s"}' \
    "$SESSION_ID" "$SOURCE" "$PROJECT_DIR" \
    | "$HOOK"
