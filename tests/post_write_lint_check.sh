#!/usr/bin/env bash
# post_write_lint_check - regression guard for hooks/post-write-lint.sh
# Broken files must WARN; valid files must stay silent; the hook must never block
# (always exit 0 - it's a fail-soft PostToolUse net, not the gate)
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOOK="$ROOT/hooks/post-write-lint.sh"
[ -x "$HOOK" ] || { echo "  [FAIL] hooks/post-write-lint.sh missing/not executable"; echo "POST_WRITE_LINT: FAIL"; exit 1; }

T="$(mktemp -d /tmp/pwl-XXXXXX)"; trap 'rm -rf "$T"' EXIT
printf '{"x": nope}\n'      > "$T/bad.json"
printf '{"x": 1}\n'         > "$T/ok.json"
printf 'def f(:\n'          > "$T/bad.py"
printf 'if then\n'          > "$T/bad.sh"
printf '# d\n```mermaid\nA-->B\n' > "$T/bad.md"
printf '# d\n```mermaid\nA-->B\n```\n' > "$T/ok.md"

run() { printf '{"tool_input":{"file_path":"%s/%s"}}' "$T" "$1" | "$HOOK" 2>&1; rc=$?; echo "RC=$rc"; }
pass=0; fail=0
expect_warn() { local o; o="$(run "$1")"; if echo "$o" | grep -q "WARN" && echo "$o" | grep -q "RC=0"; then pass=$((pass+1)); else fail=$((fail+1)); echo "  [FAIL] $1 expected WARN+exit0, got: $o"; fi; }
expect_silent() { local o; o="$(run "$1")"; if ! echo "$o" | grep -q "WARN" && echo "$o" | grep -q "RC=0"; then pass=$((pass+1)); else fail=$((fail+1)); echo "  [FAIL] $1 expected silent+exit0, got: $o"; fi; }

expect_warn bad.json; expect_warn bad.py; expect_warn bad.sh; expect_warn bad.md
expect_silent ok.json; expect_silent ok.md

echo "POST_WRITE_LINT: ${pass}/$((pass+fail)) pass"
[ "$fail" -eq 0 ] || exit 1
