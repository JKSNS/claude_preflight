#!/usr/bin/env bash
# failure-replay.sh - capture failures as permanent capability memory
#
# Every Stop-hook fire that includes a failure marker becomes a permanent
# lesson, so the same mistake is less likely to repeat in a later
# session
#
# Minimum-viable: append-only ledger at memory/failures.md. Manual capture
# (user/agent invokes when a turn went wrong). A later iteration can wire
# this into the Stop hook for auto-detection of failure markers
#
# Usage:
#   failure-replay.sh capture "<summary>" "<root-cause>" "<lesson>"
#   failure-replay.sh list
#   failure-replay.sh review                 # cat memory/failures.md
#   failure-replay.sh tail [N]               # last N entries

set -uo pipefail

PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
LEDGER="$PROJECT_ROOT/memory/failures.md"

mkdir -p "$PROJECT_ROOT/memory"

cmd_capture() {
    local summary="$1" root_cause="$2" lesson="$3"
    [ -n "$summary" ] && [ -n "$root_cause" ] && [ -n "$lesson" ] || {
        echo "usage: failure-replay.sh capture \"<summary>\" \"<root-cause>\" \"<lesson>\"" >&2
        exit 2
    }
    if [ ! -f "$LEDGER" ]; then
        cat > "$LEDGER" <<EOF
# Failure ledger

Append-only record of failures, their root cause and the lesson. Each entry is permanent capability memory.

The point: every Stop-hook fire that includes a failure becomes a permanent learning. Don't repeat. Don't pattern-match away. The agent (or human) writes here so the next session has the lesson loaded.

EOF
    fi
    cat >> "$LEDGER" <<EOF

## $(date -u +%Y-%m-%dT%H:%MZ) - $summary

**Root cause**: $root_cause

**Lesson**: $lesson
EOF
    echo "captured: $summary"
    echo "  -> $LEDGER"
}

cmd_list() {
    if [ ! -f "$LEDGER" ]; then
        echo "(no failures captured yet)"
        return 0
    fi
    grep -E "^## " "$LEDGER" | sed 's/^## /- /'
}

cmd_tail() {
    local n="${1:-3}"
    if [ ! -f "$LEDGER" ]; then
        echo "(no failures captured yet)"
        return 0
    fi
    # last N entries (each entry is ## header + 4 lines)
    awk -v n="$n" '
        $0 ~ "^## " { entries[++count] = NR }
        END {
            start = count - n + 1
            if (start < 1) start = 1
            print "Last " (count - start + 1) " failure(s):"
        }' "$LEDGER"
    grep -E "^## " "$LEDGER" | tail -n "$n" | sed 's/^## //'
}

cmd_review() {
    if [ ! -f "$LEDGER" ]; then
        echo "(no failures captured yet)"
        return 0
    fi
    cat "$LEDGER"
}

case "${1:-}" in
    capture) shift; cmd_capture "$@" ;;
    list)    cmd_list ;;
    tail)    shift; cmd_tail "$@" ;;
    review)  cmd_review ;;
    -h|--help|"")
        sed -n '4,18p' "$0" | sed 's/^# //; s/^#//'
        ;;
    *)
        echo "unknown subcommand: $1" >&2
        exit 2
        ;;
esac
