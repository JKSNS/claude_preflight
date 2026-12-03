#!/usr/bin/env bash
# preflight-rollback.sh - undo an upgrade and/or disable enforcement, WITHOUT
# deleting project doctrine
#
# Two independent actions:
#   preflight-rollback.sh [<ts>]        restore installed files from the named (or
#                                       latest) .agent/upgrade-backups/<ts>/ snapshot
#   preflight-rollback.sh --disable     unregister the PreToolUse gate hook from
#                                       ~/.claude/settings.json (gate -> OFF) - leaves
#                                       governance/, AGENTS.md, policies untouched
#   preflight-rollback.sh --list        list available upgrade backups
#
# Restoring installed files copies a backup over the live install. Disabling the hook
# edits ~/.claude/settings.json (strict-class) - it will require the approval marker
set -uo pipefail
PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_DIR"
BKROOT=".agent/upgrade-backups"

ok(){ printf '  [OK] %s\n' "$*"; }
warn(){ printf '  ! %s\n' "$*"; }

case "${1:-}" in
    --list)
        echo "upgrade backups under $BKROOT:"
        ls -1 "$BKROOT" 2>/dev/null | sed 's/^/  /' || echo "  (none)"
        exit 0
        ;;
    --disable)
        SJ="$HOME/.claude/settings.json"
        [ -f "$SJ" ] || { warn "no $SJ"; exit 0; }
        echo "Disabling the PreToolUse gate hook in $SJ (gate -> OFF; doctrine untouched)."
        echo "settings.json is strict-class - this needs the human approval marker."
        cp "$SJ" "$BKROOT/settings.json.pre-disable.$(date -u +%Y%m%dT%H%M%SZ)" 2>/dev/null || mkdir -p "$BKROOT"
        python3 - "$SJ" <<'PY'
import json, sys, re
p = sys.argv[1]
d = json.load(open(p))
hooks = d.get("hooks", {})
removed = 0
for ev, arr in list(hooks.items()):
    if not isinstance(arr, list):
        continue
    for entry in arr:
        cmds = entry.get("hooks", []) if isinstance(entry, dict) else []
        keep = [h for h in cmds if "pre-tool-policy-gate" not in str(h.get("command", ""))]
        removed += len(cmds) - len(keep)
        if isinstance(entry, dict):
            entry["hooks"] = keep
print(f"  would remove {removed} pre-tool-policy-gate hook entr(y/ies)", file=sys.stderr)
# Note: write intentionally deferred to the Write tool / ratify flow - this script
# only PREVIEWS the settings.json mutation so the strict-class gate is honored
PY
        warn "preview only - apply the settings.json edit via the Write tool or /preflight --ratify (strict-class)."
        exit 0
        ;;
    *)
        TS="${1:-}"
        [ -d "$BKROOT" ] || { warn "no backups at $BKROOT - nothing to restore"; exit 0; }
        [ -z "$TS" ] && TS="$(ls -1 "$BKROOT" 2>/dev/null | grep -E '^[0-9]{8}T' | tail -1)"
        SNAP="$BKROOT/$TS"
        [ -d "$SNAP" ] || { warn "no backup snapshot $SNAP (try --list)"; exit 1; }
        echo "Restoring installed files from $SNAP (project doctrine untouched):"
        restored=0
        while IFS= read -r f; do
            rel="${f#$SNAP/}"
            dst="$HOME/$rel"
            cp "$f" "$dst" && { ok "restored $dst"; restored=$((restored+1)); }
        done < <(find "$SNAP" -type f 2>/dev/null)
        echo ""
        echo "$restored file(s) restored. Restart Claude Code so restored hooks take effect."
        ;;
esac
