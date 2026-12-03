#!/usr/bin/env bash
# codex-pair.sh - wrapper around `codex exec` that handles quota exhaustion
#
# Reads prompt from stdin. Tries `codex exec -`. On usage-limit error,
# queues the prompt for later retry and emits an explicitly-labeled fallback
# verdict so the caller knows pair-review did NOT happen
#
# It's deliberately coarse: no auto-retry, no stand-in reviewer, no
# orchestration. A failed review is always visible and recorded, so a caller
# never mistakes the fallback for a real review
#
# Usage:
#   echo "review this" | scripts/governance/codex-pair.sh > verdict.txt
#   cat diff.md       | scripts/governance/codex-pair.sh
#
# Exit codes: 0 codex returned a review, 1 queued (codex unavailable)

set -uo pipefail

cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)" || exit 1

QUEUE_DIR=".agent/codex-queue"
mkdir -p "$QUEUE_DIR"

# Capture stdin once so we can both forward AND queue
PROMPT="$(cat)"

# Try codex; capture stderr separately so we can grep for the usage-limit signal
OUT="$(mktemp)"
ERR="$(mktemp)"
trap 'rm -f "$OUT" "$ERR"' EXIT

echo "$PROMPT" | codex exec - >"$OUT" 2>"$ERR"
CODE=$?

# Heuristic: codex CLI prints "usage limit" / "hit your usage limit" / "ratelimit"
# to stderr on quota exhaustion. If detected, queue the prompt and return
# a labeled fallback
if grep -qiE 'usage limit|rate ?limit|quota' "$ERR" 2>/dev/null; then
    TS="$(date -u +%Y%m%dT%H%M%SZ)"
    QUEUE_FILE="$QUEUE_DIR/${TS}.txt"
    printf '%s\n' "$PROMPT" > "$QUEUE_FILE"
    cat <<EOF
[codex-pair] FALLBACK - codex unavailable (usage limit / rate limit detected).
[codex-pair] Prompt queued: $QUEUE_FILE
[codex-pair] No pair-review verdict reached. Caller must decide whether to:
[codex-pair]   (a) ship without pair-review and tag artifact as "codex-pending",
[codex-pair]   (b) defer the work until codex available,
[codex-pair]   (c) drain queue manually: ls $QUEUE_DIR && cat <queued-file> | codex exec -
EOF
    exit 1
fi

# Pass through whatever codex printed, a review or a non-quota error
cat "$OUT"
exit "$CODE"
