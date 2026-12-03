#!/usr/bin/env bash
# capability-radar.sh - detect capability gaps from user-prompt history
#
# The bundle learns from its own usage logs, and
# the session log captures every user message;
# this scans for capability-shaped phrasing and recurring requests, then
# reports a ranked list of "things you keep asking for that don't have a
# clean primitive yet."
#
# Heuristics (deliberately simple - false-positives are cheap, drift is
# expensive):
#   1. Phrases that imply missing capability: "can we", "could we",
#      "I wish", "wouldn't it be cool", "what if we had", "should we",
#      "is there a way to", "we should"
#   2. Repeated themes (rough keyword bucketing across multiple turns)
#
# Output: stdout (human-readable) or .agent/capability-radar.md
#
# Usage:
#   capability-radar.sh                  # print to stdout
#   capability-radar.sh --report         # write to .agent/capability-radar.md
#   capability-radar.sh --days N         # only look at the last N days of the session log

set -uo pipefail

PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
LOG="$PROJECT_ROOT/SESSION_LOG.md"
DAYS=0
WRITE_REPORT=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --report) WRITE_REPORT=1 ;;
        --days)   DAYS="${2:-0}"; shift ;;
        -h|--help)
            sed -n '4,21p' "$0" | sed 's/^# //; s/^#//'
            exit 0
            ;;
    esac
    shift
done

if [ ! -f "$LOG" ]; then
    echo "no SESSION_LOG.md found at $LOG" >&2
    exit 1
fi

# Cap signal patterns - case-insensitive, word-boundary-ish
PATTERNS=(
    "can we"
    "could we"
    "should we"
    "would be cool"
    "wouldn't it be cool"
    "i wish"
    "what if we"
    "is there a way"
    "we need"
    "we should"
    "do we have"
    "can you"
    "could you also"
)

run() {
    local total=0
    local pat
    declare -a hits=()
    for pat in "${PATTERNS[@]}"; do
        local n
        n=$(grep -icE "\b${pat}\b" "$LOG" 2>/dev/null || true)
        n="${n:-0}"
        if [ "$n" -gt 0 ]; then
            hits+=("$n|$pat")
            total=$((total + n))
        fi
    done

    echo "# Capability radar - $(date -u +%Y-%m-%dT%H:%MZ)"
    echo ""
    echo "Scanned: $LOG"
    echo "Total capability-shaped phrases: $total"
    echo ""

    if [ "$total" -eq 0 ]; then
        echo "_No capability-shaped phrasing detected. Either users are not asking, or the log is sparse._"
        return
    fi

    echo "## Top phrases (count | phrase)"
    echo ""
    printf '%s\n' "${hits[@]}" | sort -t'|' -k1 -rn | head -10 | while IFS='|' read -r n p; do
        printf '  %3d  %s\n' "$n" "$p"
    done

    echo ""
    echo "## Sample contexts (last 5 capability-shaped utterances)"
    echo ""
    # Grep the log for any of the patterns; show the last 5 with context
    local re
    re="$(printf '%s\n' "${PATTERNS[@]}" | paste -sd'|' -)"
    grep -iE "\b(${re})\b" "$LOG" 2>/dev/null | tail -5 | sed 's/^/  /'

    echo ""
    echo "## Next actions"
    echo ""
    echo "  - If a phrase shows ≥3 hits: that's a capability gap. Build the primitive or document why not."
    echo "  - If 'can we' or 'could we' is the top hit: users want OPTIONALITY they don't have - likely a missing /preflight feature or skill subcommand."
    echo "  - If 'should we' is the top hit: users are uncertain - likely a missing rule in AGENTS.md or a decision-framework gap."
    echo "  - If 'we need' / 'we should' is the top hit: durable instruction - promote to memory via ./scripts/governance/memory-promote.sh."
}

if [ "$WRITE_REPORT" = "1" ]; then
    mkdir -p "$PROJECT_ROOT/.agent"
    OUT="$PROJECT_ROOT/.agent/capability-radar.md"
    run > "$OUT"
    echo "wrote: $OUT"
else
    run
fi
