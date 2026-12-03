#!/usr/bin/env bash
# preflight-bootstrap - first-run setup for the claude_preflight devcontainer
#
# Idempotent. Re-running re-checks each step and skips what's done
#
# Modes:
#   --post-create   Run by devcontainer.json after the container is created
#                   Non-interactive parts only (SSH keygen, settings seed)
#                   Interactive parts (gh auth, claude login) are deferred
#   --hint          Print one-line status + reminder for what's left
#                   Cheap; runs at every shell open
#   --interactive   Run all interactive steps now (gh auth, claude login,
#                   ssh-key add, preflight install in current $PWD)
#   (no flag)       Same as --interactive
#
# Files written:
#   ~/.preflight-bootstrap-done  marker (idempotent skip)
#   ~/.ssh/id_ed25519{,.pub}     SSH keypair (generated once)
#   ~/.claude/settings.json      seeded from /opt/claude_preflight if absent
#   /workspace/*                 preflight install artifacts (if user opts in)

set -uo pipefail

MODE="${1:---interactive}"
PREFLIGHT_INSTALL_URL="${PREFLIGHT_INSTALL_URL:-https://raw.githubusercontent.com/JKSNS/claude_preflight/main/install.sh}"
DONE_MARKER="$HOME/.preflight-bootstrap-done"
SSH_KEY="$HOME/.ssh/id_ed25519"
KEY_COMMENT="${KEY_COMMENT:-${USER}@$(hostname)-preflight}"

C_OK='\033[0;32m'; C_WARN='\033[1;33m'; C_INFO='\033[0;36m'; C_ERR='\033[0;31m'; C_NC='\033[0m'
log()  { echo -e "${C_INFO}[bootstrap]${C_NC} $*"; }
ok()   { echo -e "  ${C_OK}[OK]${C_NC} $*"; }
warn() { echo -e "  ${C_WARN}[WARN]${C_NC} $*"; }
err()  { echo -e "  ${C_ERR}[ERR]${C_NC} $*"; }

have() { command -v "$1" >/dev/null 2>&1; }

# ---------- step 1: SSH ed25519 key ----------
step_ssh_keygen() {
    log "Step 1: SSH ed25519 key"
    mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
    if [ -f "$SSH_KEY" ]; then
        ok "key already exists: $SSH_KEY"
    else
        ssh-keygen -t ed25519 -f "$SSH_KEY" -N "" -C "$KEY_COMMENT" >/dev/null
        ok "generated $SSH_KEY"
    fi
    if ! grep -qE '^Host github.com' "$HOME/.ssh/config" 2>/dev/null; then
        cat >> "$HOME/.ssh/config" <<EOF
Host github.com
    HostName github.com
    User git
    IdentityFile $SSH_KEY
    AddKeysToAgent yes
EOF
        chmod 600 "$HOME/.ssh/config"
        ok "added github.com to ~/.ssh/config"
    fi
}

# ---------- step 2: GitHub auth + push key (interactive) ----------
step_gh_auth() {
    log "Step 2: GitHub CLI auth + push SSH key"
    if ! have gh; then err "gh not on PATH"; return 1; fi
    if gh auth status >/dev/null 2>&1; then
        ok "gh already authenticated"
    else
        log "  launching gh auth login (interactive)"
        gh auth login --hostname github.com --git-protocol ssh --web || {
            warn "gh auth login skipped/failed - re-run with: gh auth login"
            return 0
        }
    fi
    # Push the ed25519 key to GitHub once authenticated. ssh-key add is idempotent
    # by title; duplicate keys are rejected silently which is fine
    if [ -f "${SSH_KEY}.pub" ] && gh auth status >/dev/null 2>&1; then
        gh ssh-key add "${SSH_KEY}.pub" --title "$KEY_COMMENT" 2>/dev/null \
            && ok "pushed ed25519 pubkey to GitHub" \
            || warn "ssh-key add skipped (already present or insufficient scope)"
    fi
}

# ---------- step 3: seed ~/.claude/settings.json ----------
step_settings_seed() {
    log "Step 3: ~/.claude/settings.json"
    mkdir -p "$HOME/.claude"
    if [ -f "$HOME/.claude/settings.json" ]; then
        ok "settings.json already present"
        return 0
    fi
    # In the devcontainer, settings.json.template is copied alongside this
    # script under /usr/local/share/preflight/ (see Dockerfile)
    local seed=""
    for candidate in \
        "/usr/local/share/preflight/settings.json.template" \
        "$(dirname "$0")/settings.json.template" \
        "/workspace/.devcontainer/settings.json.template"; do
        if [ -f "$candidate" ]; then seed="$candidate"; break; fi
    done
    if [ -n "$seed" ]; then
        cp "$seed" "$HOME/.claude/settings.json"
        ok "seeded settings.json from $seed"
    else
        warn "no settings.json.template found - left empty (install.sh in step 5 will populate hooks)"
    fi
}

# ---------- step 4: claude code login (interactive) ----------
step_claude_login() {
    log "Step 4: claude code login"
    if ! have claude; then err "claude not on PATH"; return 1; fi
    # `claude` stores creds at ~/.claude - the named volume in devcontainer.json
    # persists this across rebuilds
    if [ -f "$HOME/.claude/.credentials.json" ] || [ -f "$HOME/.claude/oauth_credentials.json" ]; then
        ok "claude already authenticated"
    else
        log "  launching claude (will prompt for /login on first run)"
        warn "run 'claude' and complete /login at the prompt"
    fi
}

# ---------- step 5: install preflight into current workspace (opt-in) ----------
step_preflight_install() {
    log "Step 5: install preflight into \$PWD"
    if [ "$PWD" = "$HOME" ] || [ "$PWD" = "/" ]; then
        warn "skipping - \$PWD is $PWD (cd into a project first, then re-run bootstrap)"
        return 0
    fi
    if [ ! -d "$PWD/.git" ]; then
        warn "skipping - $PWD is not a git repo (preflight expects one). git init first then re-run."
        return 0
    fi
    if [ -f "$PWD/.agent/preflight.env" ] || [ -d "$PWD/governance" ]; then
        ok "preflight appears already installed in $PWD"
        return 0
    fi
    log "  fetching + running preflight install.sh from $PREFLIGHT_INSTALL_URL"
    if ! have curl; then err "curl not on PATH"; return 1; fi
    curl -fsSL "$PREFLIGHT_INSTALL_URL" | bash || warn "install.sh exited non-zero - review output above"
}

# ---------- entrypoints ----------
case "$MODE" in
    --hint)
        if [ -f "$DONE_MARKER" ]; then
            exit 0
        fi
        echo -e "${C_INFO}claude_preflight devcontainer${C_NC}"
        echo -e "  run ${C_OK}preflight-bootstrap${C_NC} to finish setup (gh auth + claude login + preflight install)"
        ;;
    --post-create)
        step_ssh_keygen
        step_settings_seed
        ok "post-create done - open a shell and run 'preflight-bootstrap' for interactive steps"
        ;;
    --interactive|"")
        step_ssh_keygen
        step_settings_seed
        step_gh_auth
        step_claude_login
        step_preflight_install
        touch "$DONE_MARKER"
        ok "bootstrap complete - marker at $DONE_MARKER (delete to re-run)"
        ;;
    *)
        echo "usage: $0 [--post-create|--hint|--interactive]" >&2
        exit 2
        ;;
esac
