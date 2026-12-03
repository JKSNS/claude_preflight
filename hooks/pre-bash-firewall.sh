#!/usr/bin/env bash
# pre-bash-firewall.sh - Block destructive shell commands
# Installed by claude_preflight. Runs as a PreToolUse hook on Bash calls
#
# Setting the unsafe variable below to 1 bypasses it, for CTF work and exploit research

INPUT=$(cat)

# Bypass mode for CTF challenges and exploit research
if [ "${PREFLIGHT_UNSAFE:-0}" = "1" ]; then
    exit 0
fi

# Extract command field - prefer jq, fall back to python3
if command -v jq >/dev/null 2>&1; then
    CMD=$(echo "$INPUT" | jq -r '.command // empty' 2>/dev/null || echo "")
else
    CMD=$(echo "$INPUT" | python3 -c "import json,sys; print(json.load(sys.stdin).get('command',''))" 2>/dev/null || echo "")
fi

[ -z "$CMD" ] && exit 0

# ADR-0008 twin normalization (pairs with the cedar-eval.sh lexer). Match against a
# normalized form, not the raw command: (1) expand ${IFS}/$IFS → space so
# `rm${IFS}-rf${IFS}/` can't reassemble past the regex (the disclosed bypass that spanned
# BOTH layers); (2) mask quoted spans → a placeholder so inert quoted text
# (`git commit -m "...rm -rf /..."`) isn't false-blocked at this fast-path layer. The
# cedar gate (cedar-eval.sh) is the AUTHORITATIVE lexer-based detector; this firewall is the
# fast unquoted-danger pre-filter. On any python error, fall back to the raw command (fail-safe)
CMD_MATCH="$(CMD="$CMD" python3 - <<'PY' 2>/dev/null || printf '%s' "$CMD"
import os, re
c = os.environ.get("CMD", "")
c = re.sub(r"\$\{IFS\}|\$\{IFS:[-=?+][^}]*\}|\$IFS", " ", c)
out, i, n, q = [], 0, len(c), None
while i < n:
    ch = c[i]
    if q:
        if ch == q:
            q = None; out.append("Q")
        i += 1; continue
    if ch in ("'", '"'):
        q = ch; i += 1; continue
    if ch == "\\" and i + 1 < n:
        out.append(c[i]); out.append(c[i + 1]); i += 2; continue
    out.append(ch); i += 1
print("".join(out))
PY
)"
[ -z "$CMD_MATCH" ] && CMD_MATCH="$CMD"

# Hard blocks - catastrophic, no legitimate use case in a dev session
BLOCKED_PATTERNS=(
  "rm\s+-rf\s+/(\s|$)"
  "rm\s+-rf\s+~(\s|$)"
  "rm\s+-rf\s+\.(\s|$)"
  "rm\s+-rf\s+\\\$[A-Za-z_]"
  "mkfs\."
  "dd\s+.*\bif=.*\bof=/dev/[sh]d"
  "dd\s+.*\bof=/dev/[sh]d.*\bif="
  ">\s*/dev/sd"
  "DROP\s+DATABASE\b"
  "base64\s+(-d|--decode|-D)\b.*\|\s*(bash|sh|zsh)\b"
  "(bash|sh|zsh)\s+-c\s+[\"'].*base64\s+(-d|--decode|-D)"
  "\beval\s+[\"'\$]"
  "tar\s+.*--absolute-names.*--delete"
  "tar\s+.*--delete.*--absolute-names"
)

for pattern in "${BLOCKED_PATTERNS[@]}"; do
    if echo "$CMD_MATCH" | grep -qE "$pattern"; then
        echo "BLOCKED: Dangerous command matched pattern '$pattern'" >&2
        exit 2
    fi
done

exit 0
