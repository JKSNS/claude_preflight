#!/usr/bin/env bash
# install.sh - Bootstrap claude_preflight into any project
#
# Usage (from inside your project directory):
#   curl -fsSL https://raw.githubusercontent.com/JKSNS/claude_preflight/main/install.sh | bash
#
# Or clone and run:
#   git clone git@github.com:JKSNS/claude_preflight.git ~/claude_preflight
#   cd your-project && ~/claude_preflight/install.sh
#
# What it does:
#   1. Copies scripts/ into your project
#   2. Copies template configs (.graphifyignore)
#   3. Installs safety hooks + configures settings.json
#   4. Installs graphify (pip) + skill + hooks
#   5. Configures Claude Code plugins (autocompact, statusline, ccusage)
#   6. Registers the sync daemon as a persistent scheduled task
#   7. Runs preflight to validate everything
#
# Flags:
#   --force    Overwrite existing files (used by self-update)
#   --offline  Skip every step that downloads or installs software: graphify, ccusage, a
#              cargo build of Cedar and a cron package. bin/check sets the same switch
#              through the environment (named in docs/COMMANDS.md)
#
# Safe: never overwrites existing files without --force

set -uo pipefail

FORCE=false
OFFLINE="${PREFLIGHT_OFFLINE:-0}"
for arg in "$@"; do
    case "$arg" in
        --force) FORCE=true ;;
        --offline) OFFLINE=1 ;;
    esac
done

# Resolve where the preflight repo lives
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
PYTHON="python3"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

log()  { echo -e "${CYAN}[preflight]${NC} $*"; }
ok()   { echo -e "  ${GREEN}[OK]${NC} $*"; }
warn() { echo -e "  ${YELLOW}[WARN]${NC} $*"; }
fail() { echo -e "  ${RED}[FAIL]${NC} $*"; }

echo ""

echo "Claude Code Preflight - Install"
echo ""
log "Project: $PROJECT_DIR"
echo ""

cd "$PROJECT_DIR"

# step 1: copy scripts
log "Step 1: Installing scripts..."
mkdir -p scripts 2>/dev/null || true

copy_file() {
    local src="$1" dst="$2"
    if [ ! -f "$src" ]; then
        warn "Source missing: $src"
        return 0
    fi
    mkdir -p "$(dirname "$dst")" 2>/dev/null || true
    if [ -f "$dst" ] && [ "$FORCE" = false ]; then
        warn "EXISTS: $dst (skipping - use --force to overwrite)"
    else
        if cp "$src" "$dst" 2>/dev/null; then
            chmod +x "$dst" 2>/dev/null || true
            if [ -f "$dst" ] && [ "$FORCE" = true ]; then
                ok "Updated $dst"
            else
                ok "Installed $dst"
            fi
        else
            warn "Could not write $dst (permission denied - project dir may be read-only)"
        fi
    fi
}

copy_file "$SCRIPT_DIR/scripts/lifecycle/preflight.sh" "scripts/lifecycle/preflight.sh"
copy_file "$SCRIPT_DIR/scripts/graph/graphify-rebuild.sh" "scripts/graph/graphify-rebuild.sh"
copy_file "$SCRIPT_DIR/scripts/graph/graphify-sync.sh" "scripts/graph/graphify-sync.sh"
copy_file "$SCRIPT_DIR/scripts/graph/soft-references.sh" "scripts/graph/soft-references.sh"
copy_file "$SCRIPT_DIR/scripts/lifecycle/self-update.sh" "scripts/lifecycle/self-update.sh"
copy_file "$SCRIPT_DIR/scripts/graph/model-profile.sh" "scripts/graph/model-profile.sh"
copy_file "$SCRIPT_DIR/scripts/governance/governance-init.sh" "scripts/governance/governance-init.sh"
copy_file "$SCRIPT_DIR/scripts/governance/governance-check.sh" "scripts/governance/governance-check.sh"
copy_file "$SCRIPT_DIR/scripts/governance/memory-promote.sh" "scripts/governance/memory-promote.sh"
copy_file "$SCRIPT_DIR/scripts/gate/agent-gate.sh" "scripts/gate/agent-gate.sh"
copy_file "$SCRIPT_DIR/scripts/gate/cedar-eval.sh" "scripts/gate/cedar-eval.sh"

# Cedar policy bundle, required for the gate to work: without it agent-gate.sh
# calls cedar-eval and gets empty output, which used to allow everything silently
# Recursive copy because the Cedar bundle has .cedar, .cedarschema,
# entities.json and nested files
if [ -d "$SCRIPT_DIR/governance/policy/cedar" ]; then
    mkdir -p governance/policy/cedar
    cp -r "$SCRIPT_DIR/governance/policy/cedar"/* governance/policy/cedar/ 2>/dev/null || true
    ok "Installed Cedar policy bundle (governance/policy/cedar/)"
fi
copy_file "$SCRIPT_DIR/scripts/governance/adversarial-audit.sh" "scripts/governance/adversarial-audit.sh"
copy_file "$SCRIPT_DIR/scripts/governance/cross-project-ingest.sh" "scripts/governance/cross-project-ingest.sh"
copy_file "$SCRIPT_DIR/scripts/session/session-synthesize.sh" "scripts/session/session-synthesize.sh"
copy_file "$SCRIPT_DIR/scripts/governance/govern-onboard.sh" "scripts/governance/govern-onboard.sh"
copy_file "$SCRIPT_DIR/scripts/governance/staleness-scan.sh" "scripts/governance/staleness-scan.sh"
copy_file "$SCRIPT_DIR/scripts/lifecycle/uninstall.sh" "scripts/lifecycle/uninstall.sh"
copy_file "$SCRIPT_DIR/scripts/lifecycle/fresh.sh" "scripts/lifecycle/fresh.sh"
copy_file "$SCRIPT_DIR/scripts/graph/sync-health.sh" "scripts/graph/sync-health.sh"
copy_file "$SCRIPT_DIR/scripts/governance/snapshot.sh" "scripts/governance/snapshot.sh"
copy_file "$SCRIPT_DIR/scripts/session/context-pack.sh" "scripts/session/context-pack.sh"
copy_file "$SCRIPT_DIR/scripts/governance/project-ingest.sh" "scripts/governance/project-ingest.sh"
copy_file "$SCRIPT_DIR/scripts/lifecycle/repair-hooks.sh" "scripts/lifecycle/repair-hooks.sh"
copy_file "$SCRIPT_DIR/scripts/governance/council.sh" "scripts/governance/council.sh"
copy_file "$SCRIPT_DIR/scripts/lifecycle/preflight-feature.sh" "scripts/lifecycle/preflight-feature.sh"
copy_file "$SCRIPT_DIR/scripts/preflight" "scripts/preflight"

# Optional features (/goal, /soul, …) are opt-in via /preflight walkthrough
# install.sh ships only the CORE groups; extras/ (idea-log, soul, continuum, …)
# stay in the bundle and are NOT copied. Record the bundle path so
# preflight-feature.sh can find sources for opt-in installs
mkdir -p .agent
echo "$SCRIPT_DIR" > .agent/preflight-source.path
ok "Recorded preflight source path: .agent/preflight-source.path"

# Self-heal: drop any orphan hook entries in ~/.claude/settings.json that
# point at hook files that no longer exist (common after lockout recovery
# where the user removed a hook file manually)
if [ -x "$SCRIPT_DIR/scripts/lifecycle/repair-hooks.sh" ]; then
    "$SCRIPT_DIR/scripts/lifecycle/repair-hooks.sh" --apply >/dev/null 2>&1 || true
fi

echo ""

# step 2: copy templates
log "Step 2: Installing templates..."

if [ ! -f .graphifyignore ] || [ "$FORCE" = true ]; then
    if cp "$SCRIPT_DIR/templates/.graphifyignore" .graphifyignore 2>/dev/null; then
        ok "Installed .graphifyignore"
    else
        warn "Could not write .graphifyignore (project dir may be read-only)"
    fi
else
    warn "EXISTS: .graphifyignore (skipping - use --force to overwrite)"
fi

# Add graphify intermediates to .gitignore if not already there
GITIGNORE_ADDS=(
    "graphify-out/.graphify_*"
    "graphify-out/cache/"
    "graphify-out/.chunk_manifest_*"
    "graphify-out/.sync.lock"
    "graphify-out/.sync.pid"
    "graphify-out/sync.log"
    ".claude_profile"
    ".agent/.cross-project-ingest-acknowledged"
    ".agent/.last-synthesis"
    ".agent/.gate-approve"
    "audits/gate.log"
    "audits/reports/"
    ".agent/onboarding-answers.yaml"
    "archive/snapshot-*/"
    "archive/fresh-*/"
    "staleness-report.md"
    "governance/councils/"
)
if [ -f .gitignore ]; then
    added=0
    for entry in "${GITIGNORE_ADDS[@]}"; do
        if ! grep -qF "$entry" .gitignore 2>/dev/null; then
            echo "$entry" >> .gitignore 2>/dev/null && added=$((added+1)) || true
        fi
    done
    [ "$added" -gt 0 ] && ok "Updated .gitignore with graphify exclusions" || ok ".gitignore already up to date"
elif printf '%s\n' "${GITIGNORE_ADDS[@]}" > .gitignore 2>/dev/null; then
    ok "Created .gitignore"
fi

echo ""

# step 3: install safety hooks
log "Step 3: Installing safety hooks..."

HOOKS_DIR="$HOME/.claude/hooks"
mkdir -p "$HOOKS_DIR"

# Track which hooks were copied. The registration block below only registers
# hooks whose source files exist, otherwise Claude Code settings end up
# pointing at missing scripts
INSTALLED_HOOKS=""
for hook in pre-bash-firewall.sh protect-critical-files.sh post-edit-quality.sh post-write-lint.sh pre-compact-synthesize.sh pre-tool-policy-gate.sh session-start-prime.sh user-prompt-track.sh stop-continuation-contract.sh stop-completed-append.sh; do
    if [ -f "$SCRIPT_DIR/hooks/$hook" ]; then
        if cp "$SCRIPT_DIR/hooks/$hook" "$HOOKS_DIR/$hook"; then
            INSTALLED_HOOKS="$INSTALLED_HOOKS $hook"
            chmod 755 "$HOOKS_DIR/$hook"
            ok "Hook: $hook → $HOOKS_DIR/$hook"
        else
            warn "Could not install hook: $hook"
        fi
    else
        warn "Hook source missing: $SCRIPT_DIR/hooks/$hook"
    fi
done

# Configure hooks in global settings.json - update stale paths, add missing entries
GLOBAL_SETTINGS="$HOME/.claude/settings.json"
if [ -f "$GLOBAL_SETTINGS" ]; then
    INSTALLED_HOOKS="$INSTALLED_HOOKS" "$PYTHON" -c "
import json, os, sys

settings_path = '$GLOBAL_SETTINGS'
hooks_dir = '$HOOKS_DIR'

with open(settings_path) as f:
    s = json.load(f)

hooks = s.setdefault('hooks', {})
pre = hooks.setdefault('PreToolUse', [])
post = hooks.setdefault('PostToolUse', [])
precompact = hooks.setdefault('PreCompact', [])
sessionstart = hooks.setdefault('SessionStart', [])
userpromptsubmit = hooks.setdefault('UserPromptSubmit', [])
stop = hooks.setdefault('Stop', [])

desired_pre = {
    'Bash':      os.path.join(hooks_dir, 'pre-bash-firewall.sh'),
    'Edit|Write': os.path.join(hooks_dir, 'protect-critical-files.sh'),
    '*':         os.path.join(hooks_dir, 'pre-tool-policy-gate.sh'),
}
desired_post = {
    # multiple hooks may share one matcher (a list); upsert_hook appends
    'Edit|MultiEdit|Write': [
        os.path.join(hooks_dir, 'post-edit-quality.sh'),
        os.path.join(hooks_dir, 'post-write-lint.sh'),
    ],
}
desired_precompact = {
    'manual': os.path.join(hooks_dir, 'pre-compact-synthesize.sh'),
    'auto':   os.path.join(hooks_dir, 'pre-compact-synthesize.sh'),
}
desired_sessionstart = {
    'startup': os.path.join(hooks_dir, 'session-start-prime.sh'),
    'resume':  os.path.join(hooks_dir, 'session-start-prime.sh'),
    'clear':   os.path.join(hooks_dir, 'session-start-prime.sh'),
    'compact': os.path.join(hooks_dir, 'session-start-prime.sh'),
}
desired_userpromptsubmit = {
    '': os.path.join(hooks_dir, 'user-prompt-track.sh'),
}
desired_stop = {
    'continuation-contract': os.path.join(hooks_dir, 'stop-continuation-contract.sh'),
    'completed-append':      os.path.join(hooks_dir, 'stop-completed-append.sh'),
}

def upsert_hook(hook_list, matcher, command):
    hook_basename = os.path.basename(command)
    for h in hook_list:
        if h.get('matcher', '') == matcher:
            for hk in h.get('hooks', []):
                if hk.get('type') == 'command':
                    # Update if it points to the same script name anywhere
                    if os.path.basename(hk.get('command', '')) == hook_basename:
                        hk['command'] = command
                        return
            # matcher exists but this hook isn't present yet → co-locate it (allows
            # >1 hook per matcher, e.g. the post-edit and post-write lint hooks on Edit/Write)
            h.setdefault('hooks', []).append({'type': 'command', 'command': command})
            return
    hook_list.append({'matcher': matcher, 'hooks': [{'type': 'command', 'command': command}]})

# Only register a hook if its source was copied above (an env var carries
# the list), so settings.json never points at a missing script when a hook
# source is absent from the bundle
installed_hooks = set(os.environ.get('INSTALLED_HOOKS', '').split())
def installed(command):
    return os.path.basename(command) in installed_hooks

for matcher, cmd in desired_pre.items():
    if installed(cmd): upsert_hook(pre, matcher, cmd)
for matcher, cmds in desired_post.items():
    for cmd in (cmds if isinstance(cmds, list) else [cmds]):
        if installed(cmd): upsert_hook(post, matcher, cmd)
for matcher, cmd in desired_precompact.items():
    if installed(cmd): upsert_hook(precompact, matcher, cmd)
for matcher, cmd in desired_sessionstart.items():
    if installed(cmd): upsert_hook(sessionstart, matcher, cmd)
for matcher, cmd in desired_userpromptsubmit.items():
    if installed(cmd): upsert_hook(userpromptsubmit, matcher, cmd)
for matcher, cmd in desired_stop.items():
    if installed(cmd): upsert_hook(stop, matcher, cmd)

with open(settings_path, 'w') as f:
    json.dump(s, f, indent=2)
    f.write('\n')
" 2>/dev/null && ok "Global settings.json: hook paths updated" \
    || warn "Could not update global settings.json"
else
    warn "No global settings.json found - create $GLOBAL_SETTINGS and re-run"
fi

echo ""

# step 4: install graphify
log "Step 4: Installing graphify..."

if "$PYTHON" -c "import graphify" 2>/dev/null; then
    ok "graphify already installed"
elif [ "$OFFLINE" = "1" ]; then
    warn "Offline: not installing graphify (pip install graphifyy)"
else
    log "Installing graphifyy package..."
    "$PYTHON" -m pip install graphifyy -q --break-system-packages 2>/dev/null \
        || "$PYTHON" -m pip install graphifyy -q 2>/dev/null || true
    if "$PYTHON" -c "import graphify" 2>/dev/null; then
        ok "graphify installed"
    else
        fail "Could not install graphify - install manually: pip install graphifyy"
    fi
fi

# Install the graphify skill from the bundled SKILL.md (it has Ollama routing),
# not the package's built-in version, which lags behind
GRAPHIFY_SKILL_SRC="$SCRIPT_DIR/skills/graphify/SKILL.md"
GRAPHIFY_SKILL_DST="$HOME/.claude/skills/graphify/SKILL.md"
mkdir -p "$(dirname "$GRAPHIFY_SKILL_DST")"
if [ -f "$GRAPHIFY_SKILL_SRC" ] && { [ ! -f "$GRAPHIFY_SKILL_DST" ] || [ "$FORCE" = true ]; }; then
    cp "$GRAPHIFY_SKILL_SRC" "$GRAPHIFY_SKILL_DST"
    ok "Graphify skill installed from repo (Ollama-aware)"
elif [ ! -f "$GRAPHIFY_SKILL_DST" ]; then
    graphify install 2>/dev/null && ok "Graphify skill installed" || warn "Could not install graphify skill"
else
    ok "Graphify skill already installed (run --force to update)"
fi

# Install /preflight skill
PREFLIGHT_SKILL_DIR="$HOME/.claude/skills/preflight"
if [ ! -f "$PREFLIGHT_SKILL_DIR/SKILL.md" ] || [ "$FORCE" = true ]; then
    mkdir -p "$PREFLIGHT_SKILL_DIR"
    if cp "$SCRIPT_DIR/SKILL.md" "$PREFLIGHT_SKILL_DIR/SKILL.md"; then
        ok "Preflight skill installed (/preflight)"
    else
        warn "Could not install preflight skill"
    fi
else
    ok "Preflight skill already installed"
fi

# Install /govern skill
GOVERN_SKILL_DIR="$HOME/.claude/skills/govern"
GOVERN_SKILL_SRC="$SCRIPT_DIR/skills/govern/SKILL.md"
if [ -f "$GOVERN_SKILL_SRC" ]; then
    if [ ! -f "$GOVERN_SKILL_DIR/SKILL.md" ] || [ "$FORCE" = true ]; then
        mkdir -p "$GOVERN_SKILL_DIR"
        if cp "$GOVERN_SKILL_SRC" "$GOVERN_SKILL_DIR/SKILL.md"; then
            ok "Govern skill installed (/govern)"
        else
            warn "Could not install govern skill"
        fi
    else
        ok "Govern skill already installed"
    fi
fi

# Make the governance bundle locatable by scripts/governance/governance-init.sh
# This exports the bundle location in ~/.bashrc so the project's scripts know
# where the canonical templates and policies live
if ! grep -q '^export PREFLIGHT_HOME=' "$HOME/.bashrc" 2>/dev/null; then
    printf '\n# claude_preflight: governance bundle location\nexport PREFLIGHT_HOME="%s"\n' "$SCRIPT_DIR" >> "$HOME/.bashrc"
    ok "PREFLIGHT_HOME exported in .bashrc → $SCRIPT_DIR"
fi

# Install Claude Code always-on graphify hook
if grep -q "graphify" .claude/settings.json 2>/dev/null; then
    ok "Graphify Claude hook already active"
else
    graphify claude install 2>/dev/null && ok "Graphify Claude hook installed" \
        || warn "Could not install graphify Claude hook"
fi

# Install git hooks (AST rebuild on commit/checkout)
if graphify hook status 2>/dev/null | grep -q "installed"; then
    ok "Git hooks already installed"
else
    graphify hook install 2>/dev/null && ok "Git hooks installed" \
        || warn "Could not install git hooks"
fi

echo ""

# step 5: configure claude code plugins
log "Step 5: Configuring Claude Code plugins..."

GLOBAL_SETTINGS="$HOME/.claude/settings.json"

if [ -f "$GLOBAL_SETTINGS" ]; then
    "$PYTHON" -c "
import json, os

settings_path = '$GLOBAL_SETTINGS'
home = os.path.expanduser('~')
statusline_script = os.path.join(home, '.claude', 'statusline-command.sh')

with open(settings_path) as f:
    s = json.load(f)

changed = False

# autoCompact - compact context when it's getting full
if not s.get('autoCompact'):
    s['autoCompact'] = True
    changed = True

# statusLine - show model, context %, and session cost
if 'statusLine' not in s:
    s['statusLine'] = {
        'type': 'command',
        'command': f'bash {statusline_script}'
    }
    changed = True

if changed:
    with open(settings_path, 'w') as f:
        json.dump(s, f, indent=2)
        f.write('\n')
    print('settings updated')
else:
    print('already configured')
" 2>/dev/null && ok "autoCompact + statusLine configured" \
    || warn "Could not update plugin settings"

    # Install/update statusline script
    STATUSLINE_SCRIPT="$HOME/.claude/statusline-command.sh"
    if [ ! -f "$STATUSLINE_SCRIPT" ] || [ "$FORCE" = true ]; then
        if [ -f "$SCRIPT_DIR/templates/statusline-command.sh" ]; then
            cp "$SCRIPT_DIR/templates/statusline-command.sh" "$STATUSLINE_SCRIPT"
            chmod +x "$STATUSLINE_SCRIPT"
            ok "Statusline script installed: $STATUSLINE_SCRIPT"
        else
            warn "statusline-command.sh template missing - statusline not installed"
        fi
    else
        ok "Statusline script already installed"
    fi
else
    warn "No global settings.json - skipping plugin configuration"
fi

# Install ccusage (session cost tracker) if npm available
if [ "$OFFLINE" = "1" ]; then
    warn "Offline: not fetching ccusage (npx ccusage)"
elif command -v npx >/dev/null 2>&1; then
    if npx --yes ccusage --version >/dev/null 2>&1; then
        ok "ccusage available (run: npx ccusage)"
    else
        warn "ccusage install failed - run: npm install -g ccusage"
    fi
else
    warn "npm/npx not found - skipping ccusage (install node.js for cost tracking)"
fi

echo ""

# step 5b: install Cedar so the policy gate can evaluate
# Cedar is the sole policy engine (ADR 0006 - Rego/OPA purged). Without a cedar
# binary the PreToolUse gate falls to degraded mode: it blocks dangerous shell,
# secret reads and doctrine writes and allows everything else. Installing cedar
# here means the policy is enforced from the first session, no manual step. cedar comes from the cedar-policy-cli crate (binary
# name: cedar). This block replaced the legacy OPA installer, which fetched
# the purged engine and never installed the live one
log "Step 5b: Installing Cedar (policy engine)..."
CEDAR_BIN_PATH=""
if command -v cedar >/dev/null 2>&1; then
    CEDAR_BIN_PATH="$(command -v cedar)"
    ok "Cedar already on PATH ($(cedar --version 2>&1 | head -1))"
elif [ -x "$HOME/.cargo/bin/cedar" ]; then
    CEDAR_BIN_PATH="$HOME/.cargo/bin/cedar"
    ok "Cedar present at ~/.cargo/bin/cedar ($("$HOME/.cargo/bin/cedar" --version 2>&1 | head -1))"
elif [ "$OFFLINE" = "1" ]; then
    warn "Offline: not building cedar. The gate runs in degraded mode until cedar is installed"
elif command -v cargo >/dev/null 2>&1; then
    log "  Building cedar via 'cargo install cedar-policy-cli' (may take a few minutes)..."
    if cargo install cedar-policy-cli >/dev/null 2>&1; then
        CEDAR_BIN_PATH="$HOME/.cargo/bin/cedar"
        ok "Cedar installed to ~/.cargo/bin/cedar ($("$HOME/.cargo/bin/cedar" --version 2>&1 | head -1))"
    else
        warn "cargo install cedar-policy-cli FAILED - the gate runs in degraded mode until cedar is present"
        warn "  Retry: cargo install cedar-policy-cli"
    fi
else
    warn "No cedar binary and no cargo toolchain - the policy gate runs in degraded mode until"
    warn "  cedar is installed: it blocks dangerous shell, secret reads and doctrine writes, and"
    warn "  allows everything else, including network, git and deploys. To enforce the policy:"
    warn "    1. Install Rust:  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh"
    warn "    2. Install Cedar: cargo install cedar-policy-cli"
    warn "  Cedar is the sole policy engine (ADR 0006). The gate cannot enforce without it."
fi
# Put ~/.cargo/bin on PATH for future sessions if cedar lives there
if [ -n "$CEDAR_BIN_PATH" ] && [ "$CEDAR_BIN_PATH" = "$HOME/.cargo/bin/cedar" ]; then
    if ! grep -qF '.cargo/bin' "$HOME/.bashrc" 2>/dev/null; then
        printf '\n# claude_preflight: Cedar (cargo) install location\nexport PATH="$HOME/.cargo/bin:$PATH"\n' >> "$HOME/.bashrc"
        ok "Added \$HOME/.cargo/bin to PATH in .bashrc (effective in next shell)"
    fi
fi

# step 6: register persistent sync daemon
log "Step 6: Setting up persistent sync daemon..."

PROJECT_NAME="$(basename "$PROJECT_DIR")"
CRON_CMD="cd $PROJECT_DIR && ./scripts/graph/graphify-sync.sh >> graphify-out/sync.log 2>&1"
CRON_ENTRY="*/5 * * * * $CRON_CMD"

if command -v crontab >/dev/null 2>&1; then
    # Match the form written above ("cd DIR && ./scripts/..."), not an absolute path
    # that never appears in the entry. The old guard grepped for the absolute script
    # path, which never matched, so every re-run appended another two lines. And
    # self-update.sh re-runs this with --force, so an adopter's crontab grew by two
    # lines per update (6 lines after 3 runs)
    if crontab -l 2>/dev/null | grep -qF "$CRON_CMD"; then
        ok "Cron job already registered for this project"
    else
        (crontab -l 2>/dev/null; echo "# claude_preflight sync: $PROJECT_NAME"; echo "$CRON_ENTRY") | crontab - 2>/dev/null \
            && ok "Cron job registered (every 5 min)" \
            || warn "Could not register cron job"
    fi
else
    log "crontab not found - attempting to install..."
    if [ "$OFFLINE" = "1" ]; then
        log "  Offline: not installing a cron package"
    elif [ "$(id -u)" -eq 0 ]; then
        command -v apt-get >/dev/null && apt-get install -y -qq cron 2>/dev/null || true
        command -v apk >/dev/null && apk add --no-cache dcron 2>/dev/null || true
    elif sudo -n true 2>/dev/null; then
        command -v apt-get >/dev/null && sudo apt-get install -y -qq cron 2>/dev/null || true
        command -v apk >/dev/null && sudo apk add --no-cache dcron 2>/dev/null || true
    fi
    if command -v crontab >/dev/null 2>&1; then
        [ "$(id -u)" -eq 0 ] && service cron start 2>/dev/null || true
        (crontab -l 2>/dev/null; echo "# claude_preflight: $PROJECT_NAME"; echo "$CRON_ENTRY") | crontab - 2>/dev/null \
            && ok "Cron job registered (every 5 min)" || true
    else
        warn "Could not install cron - sync daemon runs as background watch process only"
    fi
fi

# Startup script for container restart persistence
STARTUP_DIR="$HOME/.claude/startup"
mkdir -p "$STARTUP_DIR"
STARTUP_SCRIPT="$STARTUP_DIR/sync-${PROJECT_NAME}.sh"

cat > "$STARTUP_SCRIPT" << STARTUP
#!/usr/bin/env bash
# Auto-start graphify sync for this project, created by claude_preflight
cd "$PROJECT_DIR" 2>/dev/null || exit 0
if [ -f scripts/graph/graphify-sync.sh ]; then
    [ -f graphify-out/.sync.pid ] && kill "\$(cat graphify-out/.sync.pid)" 2>/dev/null || true
    nohup ./scripts/graph/graphify-sync.sh --watch > graphify-out/sync.log 2>&1 &
    echo \$! > graphify-out/.sync.pid
fi
STARTUP
chmod +x "$STARTUP_SCRIPT"
ok "Startup script: $STARTUP_SCRIPT"

BASHRC="$HOME/.bashrc"
MARKER="# claude_preflight: $PROJECT_NAME"
if ! grep -qF "$MARKER" "$BASHRC" 2>/dev/null; then
    printf '\n%s\n[ -f "%s" ] && bash "%s"\n' "$MARKER" "$STARTUP_SCRIPT" "$STARTUP_SCRIPT" >> "$BASHRC"
    ok "Registered in .bashrc (survives container restart)"
else
    ok "Already in .bashrc"
fi

# Start sync daemon immediately if graph exists
mkdir -p graphify-out 2>/dev/null || true
if [ -f graphify-out/graph.json ]; then
    if [ -f graphify-out/.sync.pid ] && ps -p "$(cat graphify-out/.sync.pid)" >/dev/null 2>&1; then
        ok "Sync daemon already running (PID $(cat graphify-out/.sync.pid))"
    elif [ -f scripts/graph/graphify-sync.sh ]; then
        nohup ./scripts/graph/graphify-sync.sh --watch > graphify-out/sync.log 2>&1 &
        echo $! > graphify-out/.sync.pid
        ok "Started sync daemon (PID $!)"
    fi
else
    warn "No graph yet - sync daemon will start after /graphify builds the graph"
fi

echo ""

# step 7: run preflight
log "Step 7: Running preflight check..."
echo ""
PREFLIGHT_RC=0
bash scripts/lifecycle/preflight.sh || PREFLIGHT_RC=$?
if [ "$PREFLIGHT_RC" -ne 0 ]; then
    echo ""
    warn "Preflight reported issues (exit ${PREFLIGHT_RC}). Install completed but the project may need attention."
fi

echo ""

# Stamp version
if [ -f "$SCRIPT_DIR/VERSION" ]; then
    cp "$SCRIPT_DIR/VERSION" scripts/.preflight_version 2>/dev/null || true
    ok "Version: $(cat scripts/.preflight_version 2>/dev/null || cat "$SCRIPT_DIR/VERSION")"
fi

log "Installation complete."
echo ""
echo "  Next steps:"
echo "    1. /preflight                              # interactive walkthrough - yes/no per optional feature"
echo "    2. git add -A && git commit && git push   # save everything"
echo ""
echo "  Cost tracking:"
echo "    npx ccusage                               # session cost summary"
echo "    npx ccusage --live                        # live usage dashboard"
echo ""
echo "  Updates:"
echo "    ./scripts/lifecycle/self-update.sh --check          # check for updates"
echo "    ./scripts/lifecycle/self-update.sh                  # pull latest & reinstall"
echo ""
