#!/usr/bin/env bash
# post-write-lint.sh - PostToolUse fail-SOFT lint of the file an Edit/Write just
# touched. Imported from Hermes Agent v0.13.0 ("post-write delta linting catches
# syntax errors in Python, JSON, YAML, TOML"); extended with bash -n and Mermaid
# fence-balance (the exact mangle classes this project kept hitting: broken JSON
# fixtures, unbalanced ```mermaid fences, a doubled path in a runbook)
#
# It does NOT block (PostToolUse fires AFTER the write; the file already changed)
# It surfaces a clear warning so the agent fixes it immediately instead of shipping
# a syntax break. Advisory by design - the gate (PreToolUse) is the enforcer; this
# is the safety net that turns "broke it silently" into "broke it, told you now"
#
# Set the post-write lint variable to 0 to turn it off (see docs/HOOKS.md)
# fail open: a bug in this lint hook must never wedge the session
trap 'exit 0' ERR
[ "${PREFLIGHT_POSTWRITE_LINT:-1}" = "0" ] && exit 0

RAW="$(cat)"; [ -z "$RAW" ] && exit 0
FILE="$(printf '%s' "$RAW" | python3 -c 'import json,sys
try: d=json.load(sys.stdin)
except Exception: sys.exit(0)
ti=d.get("tool_input",{}) or {}
print(ti.get("file_path") or ti.get("notebook_path") or "")' 2>/dev/null)"
[ -z "$FILE" ] || [ ! -f "$FILE" ] && exit 0

warn() { echo "[post-write-lint] WARN $FILE: $*" >&2; }

case "$FILE" in
    *.py)
        err="$(python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$FILE" 2>&1)" \
            || warn "Python syntax error - ${err##*Error: }" ;;
    *.json)
        err="$(python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$FILE" 2>&1)" \
            || warn "invalid JSON - ${err##*Error: }" ;;
    *.yaml|*.yml)
        python3 -c 'import yaml' 2>/dev/null && {
            err="$(python3 -c 'import yaml,sys; yaml.safe_load(open(sys.argv[1]))' "$FILE" 2>&1)" \
                || warn "invalid YAML - ${err##*error: }"; } ;;
    *.toml)
        python3 -c 'import tomllib' 2>/dev/null && {
            err="$(python3 -c 'import tomllib,sys; tomllib.load(open(sys.argv[1],"rb"))' "$FILE" 2>&1)" \
                || warn "invalid TOML - ${err##*Error: }"; } ;;
    *.sh)
        err="$(bash -n "$FILE" 2>&1)" || warn "bash syntax error - $err" ;;
    *.md)
        # Mermaid fence balance: every ```mermaid must have a matching bare ``` close
        opens="$(grep -c '```mermaid' "$FILE" 2>/dev/null || echo 0)"
        allf="$(grep -c '```' "$FILE" 2>/dev/null || echo 0)"
        # total fences must be even (open+close pairs); flag obvious imbalance
        [ $(( allf % 2 )) -ne 0 ] && warn "unbalanced \`\`\` fences ($allf total - a code/mermaid block is unclosed)"
        ;;
esac
exit 0
