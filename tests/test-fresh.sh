#!/usr/bin/env bash
# tests/test-fresh.sh
source "$(dirname "$0")/lib.sh"

BUNDLE="${BUNDLE:-$(cd "$(dirname "$0")/.." && pwd)}"
echo "fresh.sh"

REPO="$(make_test_repo)"
trap "cleanup_repo $REPO" EXIT
cd "$REPO"
# fresh.sh calls snapshot.sh by its path inside the project, so copy both to matching paths
mkdir -p scripts/governance scripts/lifecycle
cp "$BUNDLE/scripts/governance/snapshot.sh" scripts/governance/
cp "$BUNDLE/scripts/lifecycle/fresh.sh" scripts/lifecycle/
chmod +x scripts/governance/snapshot.sh scripts/lifecycle/fresh.sh

it "runs without unset-variable crash under set -u"
set +e
echo "n" | bash -u ./scripts/lifecycle/fresh.sh --no-reinstall >/dev/null 2>&1
RC=$?
set -e
[ "$RC" -ne 1 ] && _record pass "" || _record fail "fresh.sh crashed (rc=$RC)"

it "snapshot directory created"
SNAPS=$(ls -1d archive/snapshot-*/ 2>/dev/null | wc -l)
[ "$SNAPS" -ge 1 ] && _record pass "" || _record fail "no snapshot created"

print_summary
