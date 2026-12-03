#!/usr/bin/env bash
# preflight-upgrade.sh - sync the INSTALLED surface (~/.claude skills + hooks) from
# the bundle, backing up the current installed copies first
#
# Fixes the "installed /govern went stale silently" gap: after a bundle update the
# globally-installed skill/hooks can lag. This re-syncs them, backs up what it
# replaces to .agent/upgrade-backups/<ts>/ (so preflight rollback can restore), and
# explains every copy/skip. Does NOT touch project doctrine (governance/, AGENTS.md)
#
#   preflight-upgrade.sh            # show plan + apply (skills + hooks)
#   preflight-upgrade.sh --dry-run  # plan only, write nothing
set -uo pipefail
PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_DIR"
DRY=0; DRYLABEL=""; [ "${1:-}" = "--dry-run" ] && { DRY=1; DRYLABEL="(dry-run) "; }

TS="$(date -u +%Y%m%dT%H%M%SZ)"
BK=".agent/upgrade-backups/$TS"
ok()   { printf '  [OK] %s\n' "$*"; }
plan() { printf '  → %s\n' "$*"; }
skip() { printf '  · %s\n' "$*"; }

echo "preflight upgrade ${DRYLABEL} - sync installed surface from bundle"
echo "  backups: $BK"
echo ""

# (installed-path, bundle-path) pairs that the installer places under ~/.claude
PAIRS=(
    "$HOME/.claude/skills/govern/SKILL.md|skills/govern/SKILL.md"
    "$HOME/.claude/hooks/pre-tool-policy-gate.sh|hooks/pre-tool-policy-gate.sh"
    "$HOME/.claude/hooks/pre-bash-firewall.sh|hooks/pre-bash-firewall.sh"
    "$HOME/.claude/hooks/stop-continuation-contract.sh|hooks/stop-continuation-contract.sh"
)

changed=0
for pair in "${PAIRS[@]}"; do
    inst="${pair%%|*}"; bun="${pair##*|}"
    [ -f "$bun" ] || { skip "bundle missing $bun - skip"; continue; }
    if [ ! -f "$inst" ]; then
        skip "not installed: $inst - skip (install.sh places it; upgrade only re-syncs existing)"
        continue
    fi
    if diff -q "$bun" "$inst" >/dev/null 2>&1; then
        ok "up-to-date: $inst"
        continue
    fi
    changed=$((changed+1))
    if [ "$DRY" = 1 ]; then
        plan "would update $inst  (from $bun)"
    else
        inst_rel="${inst#$HOME/}"
        mkdir -p "$BK/$(dirname "$inst_rel")"
        cp "$inst" "$BK/${inst#$HOME/}"
        cp "$bun" "$inst"
        ok "updated $inst  (backup: $BK/${inst#$HOME/})"
    fi
done

echo ""
if [ "$changed" -eq 0 ]; then
    echo "Nothing to upgrade - installed surface already matches the bundle."
elif [ "$DRY" = 1 ]; then
    echo "$changed file(s) would change. Re-run without --dry-run to apply."
else
    echo "$changed file(s) synced. Rollback: ./scripts/lifecycle/preflight-rollback.sh $TS"
    echo "Restart Claude Code so re-synced hooks take effect."
fi
