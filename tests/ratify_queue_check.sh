#!/usr/bin/env bash
# ratify_queue_check.sh - regression test for scripts/governance/ratify-queue.sh, the
# human-ratification staging queue. Asserts the stage→list→show→clear lifecycle:
#   (1) stage rejects a bad class (only strict|mutation allowed),
#   (2) stage creates an entry with proposed/target/class/summary + a diff,
#   (3) list surfaces the staged entry,
#   (4) show prints the target + a diff,
#   (5) clear --all empties the queue
# Runs in an isolated temp git repo so the real .agent/ratify-queue is untouched
set -uo pipefail

# Found from this file's own path, so the test also runs from an unpacked archive that
# isn't a git checkout
RQ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/governance/ratify-queue.sh"
fails=0
note() { echo "  $*"; }

t="$(mktemp -d)"
trap 'rm -rf "$t"' EXIT
cd "$t"
git init -q . 2>/dev/null || true

mkdir -p docs
printf 'old line\n' > docs/EXISTING.md
printf 'new line\n' > "$t/proposed.txt"

# (1) bad class rejected
if "$RQ" stage docs/EXISTING.md "$t/proposed.txt" bogus "should reject" >/dev/null 2>&1; then
    note "FAIL: stage accepted an invalid class"; fails=$((fails+1))
else
    note "ok: stage rejects invalid class"
fi

# (2) stage a mutation
if "$RQ" stage docs/EXISTING.md "$t/proposed.txt" mutation "swap the line" >/dev/null 2>&1; then
    note "ok: stage accepted a mutation entry"
else
    note "FAIL: stage rejected a valid entry"; fails=$((fails+1))
fi
entry="$(ls -1 "$t/.agent/ratify-queue" 2>/dev/null | head -1)"
if [ -n "$entry" ] && [ -f "$t/.agent/ratify-queue/$entry/proposed" ] && [ -s "$t/.agent/ratify-queue/$entry/diff" ]; then
    note "ok: entry has proposed content + a non-empty diff"
else
    note "FAIL: entry missing proposed/diff"; fails=$((fails+1))
fi

# (3) list surfaces it. Capture first: `list | grep -q` would SIGPIPE the
# producer (grep -q exits on first match) and `set -o pipefail` reports that 141
# as a failure even though the match succeeded
out="$("$RQ" list 2>/dev/null)"
if echo "$out" | grep -q "docs/EXISTING.md"; then
    note "ok: list surfaces the staged target"
else
    note "FAIL: list did not surface the entry"; fails=$((fails+1))
fi

# (4) show prints target + diff
out="$("$RQ" show "$entry" 2>/dev/null)"
if echo "$out" | grep -q "docs/EXISTING.md" && echo "$out" | grep -q "new line"; then
    note "ok: show prints target + proposed diff"
else
    note "FAIL: show output incomplete"; fails=$((fails+1))
fi

# (5) clear empties the queue
"$RQ" clear --all >/dev/null 2>&1
if "$RQ" list 2>/dev/null | grep -qi 'empty'; then
    note "ok: clear --all empties the queue"
else
    note "FAIL: queue not empty after clear --all"; fails=$((fails+1))
fi

if [ "$fails" -eq 0 ]; then echo "ratify_queue_check: PASS"; exit 0; else echo "ratify_queue_check: $fails FAILURE(S)"; exit 1; fi
