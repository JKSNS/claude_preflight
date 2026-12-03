#!/usr/bin/env bash
# dual-vendor-check.sh - soft gate for dual-vendor review
#
# The dual-vendor review rule in governance/templates/AGENTS.md is prose, and
# prose rules slip under pressure unless they show up at the moment of
# decision. This script puts the rule in front of the agent right when a
# review, merge or ship is about to happen
#
# It doesn't enforce a hard deny (the Cedar schema
# lacks an author_vendor field; adding would touch strict-class). Instead:
#   - Called by the agent (or a hook) when "review/merge/approve/ship/land"
#     phrasing is detected
#   - Prints the dual-vendor requirement + asks: was the reviewer a
#     different vendor? Records the answer to .agent/dual-vendor-log.jsonl
#
# Usage:
#   dual-vendor-check.sh check <change-class> <author-vendor>
#       → exit 0 if compliance assertable, 1 if violation, 2 if uncertain
#   dual-vendor-check.sh log <change-class> <author-vendor> <reviewer-vendor> <status>
#       → record the resolution
#   dual-vendor-check.sh stats
#       → show compliance rate over time

set -uo pipefail

PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
LOG="$PROJECT_ROOT/.agent/dual-vendor-log.jsonl"
mkdir -p "$(dirname "$LOG")"
touch "$LOG"

# Change classes that REQUIRE dual-vendor review (per AGENTS.md doctrine)
GATED_CLASSES="policy deployment security dependency"

is_gated() {
    local cls="$1"
    case " $GATED_CLASSES " in
        *" $cls "*) return 0 ;;
        *)          return 1 ;;
    esac
}

cmd_check() {
    local cls="${1:-}" author="${2:-}"
    [ -n "$cls" ] && [ -n "$author" ] || {
        echo "usage: dual-vendor-check.sh check <change-class> <author-vendor>" >&2
        exit 2
    }
    if ! is_gated "$cls"; then
        echo "  $cls is not a gated class; dual-vendor not required"
        return 0
    fi
    echo "   DUAL-VENDOR REVIEW REQUIRED"
    echo "    Change class: $cls"
    echo "    Author vendor: $author"
    echo "    Reviewer MUST be a different model vendor."
    echo ""
    echo "  What to do BEFORE landing:"
    echo "    1. Identify a reviewer of a different vendor (e.g. if Claude → Codex; if Codex → Claude/Hermes/Ollama)"
    echo "    2. Pair-review the change with that reviewer"
    echo "    3. Record the resolution:"
    echo "       ./scripts/governance/dual-vendor-check.sh log $cls $author <reviewer-vendor> compliant"
    echo ""
    echo "  If same-vendor review is the only option (rare):"
    echo "       ./scripts/governance/dual-vendor-check.sh log $cls $author $author waived \"<rationale>\""
    return 2
}

cmd_log() {
    local cls="${1:-}" author="${2:-}" reviewer="${3:-}" status="${4:-}" rationale="${5:-}"
    [ -n "$cls" ] && [ -n "$author" ] && [ -n "$reviewer" ] && [ -n "$status" ] || {
        echo "usage: dual-vendor-check.sh log <class> <author> <reviewer> <compliant|violated|waived> [rationale]" >&2
        exit 2
    }
    python3 -c "
import json
entry = {
    'date': '$(date -u +%Y-%m-%dT%H:%MZ)',
    'change_class': '$cls',
    'author_vendor': '$author',
    'reviewer_vendor': '$reviewer',
    'status': '$status',
    'rationale': $(printf '%s' "$rationale" | python3 -c 'import sys,json; print(json.dumps(sys.stdin.read()))'),
    'same_vendor': '$author' == '$reviewer',
}
with open('$LOG', 'a') as f:
    f.write(json.dumps(entry) + '\n')
print('logged: $cls $author/$reviewer = $status')
"
}

cmd_stats() {
    python3 -c "
import json
entries = []
for line in open('$LOG'):
    try: entries.append(json.loads(line))
    except Exception: continue
n = len(entries)
if n == 0:
    print('  (no entries yet)'); exit(0)
compliant = sum(1 for e in entries if e.get('status') == 'compliant')
violated  = sum(1 for e in entries if e.get('status') == 'violated')
waived    = sum(1 for e in entries if e.get('status') == 'waived')
same_v    = sum(1 for e in entries if e.get('same_vendor'))
print(f'  total entries: {n}')
print(f'    compliant: {compliant}')
print(f'    violated:  {violated}')
print(f'    waived:    {waived}')
print(f'  same-vendor incidents: {same_v} ({same_v/n*100:.0f}%)')
print(f'  cross-vendor incidents: {n-same_v} ({(n-same_v)/n*100:.0f}%)')
"
}

case "${1:-}" in
    check) shift; cmd_check "$@" ;;
    log)   shift; cmd_log   "$@" ;;
    stats) cmd_stats ;;
    -h|--help|"")
        sed -n '4,22p' "$0" | sed 's/^# //; s/^#//'
        ;;
    *) echo "unknown: $1" >&2; exit 2 ;;
esac
