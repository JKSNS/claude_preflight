#!/usr/bin/env bash
# Gates actions on the agent's historical calibration
#
# Reads outcome-ledger.sh stats. For a proposed action in <category>, prints
# the agent's historical calibration rate for that category - and a verdict:
#   proceed at ≥70% correct, or under 10 samples (no signal yet)
#   caution at 40-69% correct
#   stop under 40% correct (history says you're guessing)
#
# It reads the outcome ledger, so it needs data before it means anything:
# until a category has 10 resolved decisions it's informational only
#
# Usage:
#   check <category>              print calibration and verdict
#   gate  <category> "<action>"   exit 0 proceed, 1 caution, 2 stop

set -uo pipefail

PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
LEDGER="$PROJECT_ROOT/.agent/outcomes.jsonl"

if [ ! -f "$LEDGER" ]; then
    echo "  no outcome ledger yet - confidence-gate is informational only until decisions accumulate"
    [ "${1:-}" = "gate" ] && exit 0
    exit 0
fi

calc() {
    local cat="$1"
    python3 -c "
import json
entries = []
for line in open('$LEDGER'):
    try: entries.append(json.loads(line))
    except Exception: continue
if '$cat':
    entries = [e for e in entries if e.get('category') == '$cat']
resolved = [e for e in entries if e.get('correct') is not None]
correct = [e for e in resolved if e.get('correct') is True]
n = len(resolved)
acc = (len(correct) / n * 100) if n > 0 else 0
print(f'{n},{acc:.1f}')
"
}

cmd_check() {
    local cat="${1:-}"
    [ -n "$cat" ] || { echo "usage: confidence-gate.sh check <category>" >&2; exit 2; }
    local stats; stats="$(calc "$cat")"
    local n acc; IFS=',' read -r n acc <<< "$stats"
    echo "  category:           $cat"
    echo "  resolved decisions: $n"
    # Even at cold start, prompt the user to record the
    # prediction opportunity. Otherwise the gate stays "not active yet" forever
    # because nobody seeds the data
    record_opportunity() {
        echo ""
        echo "  Record this decision opportunity (grows calibration dataset):"
        echo "    ./scripts/extras/outcome-ledger.sh quick \"<what you're about to do>\" $cat"
        echo "  Then resolve later:"
        echo "    ./scripts/extras/outcome-ledger.sh resolve <D-NNNN> \"<actual outcome>\" correct|wrong|partial"
    }
    if [ "$n" -lt 10 ]; then
        echo "  verdict:            PROCEED - cold-start (n<10; gate is informational)"
        record_opportunity
        return 0
    fi
    echo "  calibration:        $acc% correct"
    local pct_int; pct_int=$(printf '%.0f' "$acc")
    if [ "$pct_int" -ge 70 ]; then
        echo "  verdict:            PROCEED - historical calibration is strong"
        record_opportunity
        return 0
    elif [ "$pct_int" -ge 40 ]; then
        echo "  verdict:            CAUTION - historically you're right ~half the time; gather more evidence before committing"
        record_opportunity
        return 1
    else
        echo "  verdict:            STOP - historically you guess in this category; require external review (codex, council, human) before action"
        record_opportunity
        return 2
    fi
}

cmd_gate() {
    local cat="${1:-}" action="${2:-}"
    [ -n "$cat" ] && [ -n "$action" ] || { echo "usage: confidence-gate.sh gate <category> \"<action>\"" >&2; exit 2; }
    echo "  proposed action: $action"
    cmd_check "$cat"
}

case "${1:-}" in
    check) shift; cmd_check "$@" ;;
    gate)  shift; cmd_gate "$@" ;;
    -h|--help|"")
        sed -n '4,18p' "$0" | sed 's/^# //; s/^#//'
        ;;
    *) echo "unknown: $1" >&2; exit 2 ;;
esac
