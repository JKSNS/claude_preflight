#!/usr/bin/env bash
# outcome-ledger.sh - per-decision outcome tracking
#
# Append-only ledger of decisions made + their outcome 7-30 days later
# The calibration gate in scripts/extras/ reads it to score the agent's
# track record per category
#
# Calibration data has to accumulate before that gate has anything to
# gate on
#
# Schema:
#   { decision_id, date, category, what, predicted_outcome, actual_outcome,
#     correct (bool|null), notes }
#
# Categories: policy | architecture | dependency | scope | implementation |
#             prediction | other
#
# Usage:
#   outcome-ledger.sh record <category> "<what>" "<predicted-outcome>"
#       → returns decision_id (D-NNNN)
#   outcome-ledger.sh resolve <decision_id> "<actual-outcome>" [correct|wrong|partial]
#   outcome-ledger.sh stats [<category>]
#       → calibration: how often "predicted X" matched "actual X"
#   outcome-ledger.sh list [--open|--resolved] [<category>]
#   outcome-ledger.sh show <decision_id>

set -uo pipefail

PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
LEDGER="$PROJECT_ROOT/.agent/outcomes.jsonl"
mkdir -p "$(dirname "$LEDGER")"
touch "$LEDGER"

next_id() {
    local max
    max=$(awk -F'"decision_id":' '{print $2}' "$LEDGER" 2>/dev/null | grep -oE '"D-[0-9]+"' | grep -oE '[0-9]+' | sort -n | tail -1)
    max="${max:-0}"
    printf 'D-%04d' $((max + 1))
}

cmd_record() {
    local cat="${1:-}" what="${2:-}" predicted="${3:-}"
    [ -n "$cat" ] && [ -n "$what" ] && [ -n "$predicted" ] || {
        echo "usage: outcome-ledger.sh record <category> \"<what>\" \"<predicted-outcome>\"" >&2; exit 2
    }
    local id; id="$(next_id)"
    python3 -c "
import json
entry = {
    'decision_id': '$id',
    'date': '$(date -u +%Y-%m-%dT%H:%MZ)',
    'category': '$cat',
    'what': $(printf '%s' "$what" | python3 -c 'import sys,json; print(json.dumps(sys.stdin.read()))'),
    'predicted_outcome': $(printf '%s' "$predicted" | python3 -c 'import sys,json; print(json.dumps(sys.stdin.read()))'),
    'actual_outcome': None,
    'correct': None,
    'resolved_date': None,
}
with open('$LEDGER', 'a') as f:
    f.write(json.dumps(entry) + '\n')
print('$id')
"
}

# A one-line capture, because a ledger that's tedious to fill in gets
# abandoned
# Splits the predicted-outcome from the what; default category=scope
cmd_quick() {
    local decision="${1:-}"
    local cat="${2:-scope}"
    [ -n "$decision" ] || { echo "usage: outcome-ledger.sh quick \"<decision>\" [<category>]" >&2; exit 2; }
    cmd_record "$cat" "$decision" "expected to be correct (no explicit prediction)"
}

cmd_resolve() {
    local id="${1:-}" actual="${2:-}" status="${3:-correct}"
    [ -n "$id" ] && [ -n "$actual" ] || {
        echo "usage: outcome-ledger.sh resolve <decision_id> \"<actual-outcome>\" [correct|wrong|partial]" >&2; exit 2
    }
    python3 -c "
import json
lines = open('$LEDGER').readlines()
found = False
out = []
for line in lines:
    try:
        e = json.loads(line)
    except Exception:
        out.append(line); continue
    if e.get('decision_id') == '$id':
        e['actual_outcome'] = $(printf '%s' "$actual" | python3 -c 'import sys,json; print(json.dumps(sys.stdin.read()))')
        status = '$status'
        if status == 'correct': e['correct'] = True
        elif status == 'wrong': e['correct'] = False
        elif status == 'partial': e['correct'] = 'partial'
        e['resolved_date'] = '$(date -u +%Y-%m-%dT%H:%MZ)'
        found = True
    out.append(json.dumps(e) + '\n')
if not found:
    raise SystemExit('decision $id not found')
open('$LEDGER', 'w').writelines(out)
print('resolved $id: $status')
"
}

cmd_stats() {
    local cat="${1:-}"
    python3 -c "
import json, sys
entries = []
for line in open('$LEDGER'):
    try: entries.append(json.loads(line))
    except Exception: continue
if '$cat':
    entries = [e for e in entries if e.get('category') == '$cat']
total = len(entries)
resolved = [e for e in entries if e.get('correct') is not None]
correct = [e for e in resolved if e.get('correct') is True]
wrong = [e for e in resolved if e.get('correct') is False]
partial = [e for e in resolved if e.get('correct') == 'partial']
open_n = total - len(resolved)
print(f'  category: {\"$cat\" or \"all\"}')
print(f'  total decisions:    {total}')
print(f'  resolved:           {len(resolved)} ({len(correct)} correct, {len(wrong)} wrong, {len(partial)} partial)')
print(f'  open (no outcome):  {open_n}')
if resolved:
    acc = len(correct) / len(resolved) * 100
    print(f'  calibration rate:   {acc:.1f}% correct (n={len(resolved)})')
    if len(resolved) < 10:
        print('  (sample size <10; calibration not yet meaningful)')
"
}

cmd_list() {
    local filter=""
    local cat=""
    for arg in "$@"; do
        case "$arg" in
            --open) filter="open" ;;
            --resolved) filter="resolved" ;;
            *) cat="$arg" ;;
        esac
    done
    python3 -c "
import json
for line in open('$LEDGER'):
    try: e = json.loads(line)
    except Exception: continue
    if '$cat' and e.get('category') != '$cat': continue
    if '$filter' == 'open' and e.get('correct') is not None: continue
    if '$filter' == 'resolved' and e.get('correct') is None: continue
    status = '?' if e.get('correct') is None else ('[OK]' if e['correct'] is True else ('[X]' if e['correct'] is False else '~'))
    print(f\"  {status} {e['decision_id']}  [{e.get('category'):<14}]  {(e.get('what') or '')[:60]}\")
"
}

cmd_show() {
    local id="${1:-}"
    [ -n "$id" ] || { echo "usage: outcome-ledger.sh show <decision_id>" >&2; exit 2; }
    python3 -c "
import json
for line in open('$LEDGER'):
    try: e = json.loads(line)
    except Exception: continue
    if e.get('decision_id') == '$id':
        print(json.dumps(e, indent=2)); break
else:
    raise SystemExit('$id not found')
"
}

case "${1:-}" in
    record)  shift; cmd_record "$@" ;;
    quick)   shift; cmd_quick "$@" ;;
    resolve) shift; cmd_resolve "$@" ;;
    stats)   shift; cmd_stats "$@" ;;
    list|ls) shift; cmd_list "$@" ;;
    show)    shift; cmd_show "$@" ;;
    -h|--help|"")
        sed -n '4,28p' "$0" | sed 's/^# //; s/^#//'
        ;;
    *) echo "unknown: $1" >&2; exit 2 ;;
esac
