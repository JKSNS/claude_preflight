#!/usr/bin/env bash
# preflight-devcontainer-init.sh - scaffold a .devcontainer/ in a target project
#
# Copies the canonical devcontainer template (Dockerfile + devcontainer.json +
# bootstrap.sh + settings.json.template) into <target>/.devcontainer/
# Target opens in VS Code → Reopen in Container → 10-minute first build →
# `preflight-bootstrap` finishes setup (gh auth + claude login + install.sh
# pulled fresh from this repo's main branch)
#
# Usage:
#   ./scripts/lifecycle/preflight-devcontainer-init.sh [<target-project-dir>]
#       (defaults to cwd; target must be a git repo)
#
# Flags:
#   --force   Overwrite existing .devcontainer/* files
#
# Acceptance: target/.devcontainer/ exists with 4 files, all readable

set -uo pipefail

FORCE=0
TARGET=""
for arg in "$@"; do
    case "$arg" in
        --force) FORCE=1 ;;
        --help|-h)
            sed -n '2,18p' "$0"
            exit 0
            ;;
        *) TARGET="$arg" ;;
    esac
done

TARGET="${TARGET:-$PWD}"
if [ ! -d "$TARGET" ]; then
    echo "[devcontainer-init] target dir does not exist: $TARGET" >&2
    exit 1
fi
TARGET="$(cd "$TARGET" && pwd)"

SOURCE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TEMPLATE_DIR="$SOURCE/governance/templates/devcontainer"
if [ ! -d "$TEMPLATE_DIR" ]; then
    echo "[devcontainer-init] template dir missing: $TEMPLATE_DIR" >&2
    echo "[devcontainer-init] (are you running this from inside the claude_preflight repo?)" >&2
    exit 2
fi

if [ ! -d "$TARGET/.git" ]; then
    echo "[devcontainer-init] WARNING: $TARGET is not a git repo - preflight install.sh will fail at step 5." >&2
fi

DEST="$TARGET/.devcontainer"
mkdir -p "$DEST"

copied=0
skipped=0
for f in Dockerfile devcontainer.json bootstrap.sh settings.json.template README.md; do
    src="$TEMPLATE_DIR/$f"
    dst="$DEST/$f"
    if [ ! -f "$src" ]; then
        echo "[devcontainer-init] missing in template: $f - skipping" >&2
        continue
    fi
    if [ -f "$dst" ] && [ "$FORCE" -ne 1 ]; then
        echo "[devcontainer-init] SKIP $f (already present; use --force to overwrite)"
        skipped=$((skipped+1))
        continue
    fi
    cp "$src" "$dst"
    [ "$f" = "bootstrap.sh" ] && chmod 755 "$dst"
    echo "[devcontainer-init] copied $f"
    copied=$((copied+1))
done

cat <<EOF

[devcontainer-init] DONE. $copied file(s) copied, $skipped skipped.

Next steps for the user in $TARGET:
  1. Commit .devcontainer/ to git:    git add .devcontainer && git commit -m "Add claude_preflight devcontainer"
  2. Open the project in VS Code
  3. F1 → "Dev Containers: Reopen in Container"
  4. First build takes ~10 minutes (Cedar from cargo is the long pole)
  5. In the container terminal:      preflight-bootstrap
     This runs: gh auth login → ssh-key add → claude /login prompt → install.sh

What's NOT baked in:
  - GitHub credentials (use \`gh auth login\` at first run)
  - Anthropic credentials (use \`claude\` /login at first run)
  - SSH key (generated at first run; pushed to GitHub via gh ssh-key add)

The Dockerfile installs preflight via the canonical install.sh one-liner at
first \`preflight-bootstrap\` run - image stays generic, bundle always current.
EOF
