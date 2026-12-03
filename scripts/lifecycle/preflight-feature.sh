#!/usr/bin/env bash
# preflight-feature.sh - per-feature install/remove/status for the
# optional features /preflight onboarding walks through
#
# Why this exists: install.sh ships CORE only (hooks, gate, methodology
# bundle, base scripts). Optional features (goal milestones, SOUL
# personas, devcontainer scaffold, council suggestion rule, Ollama for
# graphify) are opt-in via the /preflight skill, which calls this script
# per-feature based on user yes/no answers
#
# Source files live in the preflight bundle clone whose path was
# recorded at install time at .agent/preflight-source.path
#
# Usage:
#   preflight-feature.sh install <feature>
#   preflight-feature.sh remove  <feature>
#   preflight-feature.sh status  <feature>
#   preflight-feature.sh list
#
# Features:
#   ollama - pick the Ollama model graphify uses (writes .agent/graphify-model)
#   graph - build/rebuild the code graph
#   goal - install milestone.sh + seed MILESTONES.md
#   soul - install soul.sh + persona templates
#   council - append council-suggest rule to AGENTS.md / governance/AGENTS.md
#   coherence - design spine (docs/ARCHITECTURE.md + methodology/decisions ADRs)
#              + enables the governance-check coherence gate

set -uo pipefail

PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_ROOT"

SOURCE_PATH_FILE=".agent/preflight-source.path"
if [ ! -f "$SOURCE_PATH_FILE" ]; then
    echo "[preflight-feature] FATAL: $SOURCE_PATH_FILE missing. Run install.sh from the preflight bundle clone first." >&2
    exit 2
fi
SOURCE="$(cat "$SOURCE_PATH_FILE")"
if [ ! -d "$SOURCE" ]; then
    echo "[preflight-feature] FATAL: source bundle dir does not exist: $SOURCE" >&2
    echo "[preflight-feature] Update $SOURCE_PATH_FILE to point at your preflight clone." >&2
    exit 2
fi

C_OK='\033[0;32m'; C_WARN='\033[1;33m'; C_INFO='\033[0;36m'; C_ERR='\033[0;31m'; C_NC='\033[0m'
log()  { echo -e "${C_INFO}[feature]${C_NC} $*"; }
ok()   { echo -e "  ${C_OK}[OK]${C_NC} $*"; }
warn() { echo -e "  ${C_WARN}[WARN]${C_NC} $*"; }
err()  { echo -e "  ${C_ERR}[ERR]${C_NC} $*" >&2; }

copy_if() {
    local src="$1" dst="$2"
    if [ ! -f "$src" ]; then err "missing source: $src"; return 1; fi
    mkdir -p "$(dirname "$dst")"
    cp "$src" "$dst"
    [ "${3:-}" = "exec" ] && chmod 755 "$dst"
    ok "copied $dst"
}

# ollama
install_ollama() {
    log "Ollama model picker for graphify"
    if ! command -v ollama >/dev/null 2>&1; then
        warn "ollama not on PATH"
        echo ""
        echo "  Install Ollama first (graphify will be skipped until then):"
        echo "    curl -fsSL https://ollama.com/install.sh | sh"
        echo ""
        echo "  Then re-run: ./scripts/lifecycle/preflight-feature.sh install ollama"
        return 1
    fi
    local models
    models="$(ollama list 2>/dev/null | awk 'NR>1 {print $1}')"
    if [ -z "$models" ]; then
        warn "ollama installed but no models pulled"
        echo "  Pull a model first, e.g.: ollama pull Qwen/Qwen-AgentWorld-35B-A3B"
        return 1
    fi
    echo "  Available models:"
    local i=1
    while IFS= read -r m; do
        [ -z "$m" ] && continue
        echo "    $i) $m"
        i=$((i+1))
    done <<< "$models"
    echo ""
    read -r -p "  Pick model number (or blank to skip): " choice
    if [ -z "$choice" ]; then warn "skipped"; return 0; fi
    local picked
    picked="$(echo "$models" | sed -n "${choice}p")"
    if [ -z "$picked" ]; then err "invalid choice"; return 1; fi
    mkdir -p .agent
    echo "$picked" > .agent/graphify-model
    ok "set graphify model: $picked (.agent/graphify-model)"
}
remove_ollama() {
    rm -f .agent/graphify-model && ok "removed .agent/graphify-model"
}
status_ollama() {
    if [ -f .agent/graphify-model ]; then
        echo "configured: $(cat .agent/graphify-model)"
    else
        echo "not configured"
    fi
}

# graph
install_graph() {
    log "Knowledge graph build"
    if ! command -v graphify >/dev/null 2>&1; then
        err "graphify not on PATH - was install.sh skipped?"
        return 1
    fi
    graphify .
    ok "knowledge graph built - see graphify-out/"
}
remove_graph() {
    if [ -d graphify-out ]; then
        rm -rf graphify-out && ok "removed graphify-out/"
    fi
}
status_graph() {
    if [ -f graphify-out/GRAPH_REPORT.md ]; then
        head -10 graphify-out/GRAPH_REPORT.md | grep -E "(nodes|edges)" | head -2
    else
        echo "not built"
    fi
}

# goal
install_goal() {
    log "Goal milestones (/goal)"
    copy_if "$SOURCE/scripts/extras/milestone.sh" "scripts/extras/milestone.sh" exec
    if [ ! -f "MILESTONES.md" ] && [ -f "$SOURCE/governance/templates/MILESTONES.md" ]; then
        cp "$SOURCE/governance/templates/MILESTONES.md" "MILESTONES.md"
        ok "seeded MILESTONES.md"
    else
        ok "MILESTONES.md already present"
    fi
}
remove_goal() {
    rm -f scripts/extras/milestone.sh && ok "removed scripts/extras/milestone.sh"
    if [ -f MILESTONES.md ]; then
        warn "MILESTONES.md preserved (rm by hand if you want)"
    fi
}
status_goal() {
    [ -x scripts/extras/milestone.sh ] && echo "installed" || echo "not installed"
}

# soul
install_soul() {
    log "SOUL personas (per-project agent tone)"
    copy_if "$SOURCE/scripts/extras/soul.sh" "scripts/extras/soul.sh" exec
    mkdir -p governance/templates/personas
    local n=0
    for p in "$SOURCE/governance/templates/personas"/*.md; do
        [ -f "$p" ] || continue
        cp "$p" "governance/templates/personas/$(basename "$p")"
        n=$((n+1))
    done
    ok "installed $n persona templates (governance/templates/personas/)"
    echo "  Activate one: ./scripts/extras/soul.sh set caveman    (or any of: $(ls governance/templates/personas/*.md | xargs -n1 basename | sed 's/\.md$//' | tr '\n' ' '))"
}
remove_soul() {
    rm -f scripts/extras/soul.sh
    rm -rf governance/templates/personas
    rm -f SOUL.md
    ok "removed scripts/extras/soul.sh, persona templates, and SOUL.md"
}
status_soul() {
    if [ -x scripts/extras/soul.sh ]; then
        local cur; cur="$(./scripts/extras/soul.sh current 2>/dev/null || echo unknown)"
        echo "installed (active persona: $cur)"
    else
        echo "not installed"
    fi
}

# council
install_council() {
    log "Council suggestion (agent-initiated council on architectural decisions)"
    local target=""
    [ -f governance/AGENTS.md ] && target="governance/AGENTS.md"
    [ -z "$target" ] && [ -f AGENTS.md ] && target="AGENTS.md"
    if [ -z "$target" ]; then
        err "no AGENTS.md found - run ./scripts/governance/governance-init.sh first"
        return 1
    fi
    if grep -q "Council-grade decisions" "$target"; then
        ok "council rule already present in $target"
        return 0
    fi
    cat >> "$target" <<'EOF'

## Council-grade decisions

When you are about to draft a recommendation for:
- an architectural decision (where the chosen path is hard to reverse),
- a multi-option tradeoff with stakes,
- a research direction the user will spend hours on,
- or anything the user has framed with "agent team", "war room", "council this", "pressure-test", or "help me decide" - ...SURFACE the council option BEFORE drafting. Phrasing template:

> "This looks council-grade - want me to run `./scripts/governance/council.sh decide "<question>"`, or push through with my read?"

The user decides. The agent's failure mode here is NOT skipping a council - it's making the choice for the user by drafting confidently without offering it.
EOF
    ok "appended council rule to $target"
}
remove_council() {
    local target=""
    [ -f governance/AGENTS.md ] && target="governance/AGENTS.md"
    [ -z "$target" ] && [ -f AGENTS.md ] && target="AGENTS.md"
    if [ -z "$target" ]; then warn "no AGENTS.md"; return 0; fi
    if ! grep -q "Council-grade decisions" "$target"; then
        ok "council rule not present in $target"
        return 0
    fi
    # Strip from "## Council-grade decisions" to end of file or next H2
    awk 'BEGIN{skip=0} /^## Council-grade decisions/{skip=1} skip && /^## / && !/^## Council-grade/{skip=0} !skip{print}' "$target" > "$target.tmp"
    mv "$target.tmp" "$target"
    ok "removed council rule from $target"
}
status_council() {
    local target=""
    [ -f governance/AGENTS.md ] && target="governance/AGENTS.md"
    [ -z "$target" ] && [ -f AGENTS.md ] && target="AGENTS.md"
    if [ -n "$target" ] && grep -q "Council-grade decisions" "$target"; then
        echo "enabled (in $target)"
    else
        echo "disabled"
    fi
}

# coherence
install_coherence() {
    log "Coherence layer (anti-forgetting for system design - proposal 26)"
    # Scaffold the design spine if absent. Authored, not generated: a stub with
    # placeholder text is deliberately flagged by governance-check until a human
    # populates it (auto-generated component dumps are the ignored-stub failure)
    if [ ! -f docs/ARCHITECTURE.md ]; then
        if copy_if "$SOURCE/governance/templates/docs/ARCHITECTURE.md" "docs/ARCHITECTURE.md"; then
            warn "docs/ARCHITECTURE.md scaffolded from template - POPULATE it (authored content, not a stub)"
        else
            err "could not scaffold design spine from \$SOURCE - aborting coherence install (gate NOT enabled)"
            return 1
        fi
    else
        ok "docs/ARCHITECTURE.md already present"
    fi
    # Scaffold the ADR decisions dir + template
    mkdir -p methodology/decisions
    if [ ! -f methodology/decisions/0000-template.md ] && [ -f "$SOURCE/governance/templates/methodology-tree/decisions/0000-template.md" ]; then
        cp "$SOURCE/governance/templates/methodology-tree/decisions/0000-template.md" methodology/decisions/0000-template.md
        ok "seeded methodology/decisions/0000-template.md"
    fi
    # Enable the gate for this project
    mkdir -p .agent
    touch .agent/coherence-enabled
    ok "enabled coherence checks (.agent/coherence-enabled)"
    echo "  Next: populate docs/ARCHITECTURE.md and add ADRs, then ./scripts/governance/governance-check.sh until green."
}
remove_coherence() {
    rm -f .agent/coherence-enabled && ok "removed .agent/coherence-enabled (gate disabled)"
    warn "docs/ARCHITECTURE.md and methodology/decisions/ preserved (rm by hand if you want)"
}
status_coherence() {
    if [ -f .agent/coherence-enabled ]; then
        local adr=0
        [ -d methodology/decisions ] && adr=$(find methodology/decisions -maxdepth 1 -name '[0-9]*.md' ! -name '0000-*' 2>/dev/null | wc -l | tr -d ' ')
        echo "enabled (spine: $([ -f docs/ARCHITECTURE.md ] && echo present || echo MISSING), ADRs: $adr)"
    else
        echo "not enabled"
    fi
}

# dispatcher
case "${1:-}" in
    install)
        feature="${2:-}"
        case "$feature" in
            ollama)  install_ollama ;;
            graph)   install_graph ;;
            goal)    install_goal ;;
            soul)    install_soul ;;
            council) install_council ;;
            coherence) install_coherence ;;
            *) err "unknown feature: $feature"; exit 2 ;;
        esac
        ;;
    remove|uninstall)
        feature="${2:-}"
        case "$feature" in
            ollama)  remove_ollama ;;
            graph)   remove_graph ;;
            goal)    remove_goal ;;
            soul)    remove_soul ;;
            council) remove_council ;;
            coherence) remove_coherence ;;
            *) err "unknown feature: $feature"; exit 2 ;;
        esac
        ;;
    status)
        feature="${2:-}"
        if [ -z "$feature" ]; then
            for f in ollama graph goal soul council coherence; do
                printf '  %-10s : %s\n' "$f" "$(case $f in
                    ollama)  status_ollama ;;
                    graph)   status_graph ;;
                    goal)    status_goal ;;
                    soul)    status_soul ;;
                    council) status_council ;;
                    coherence) status_coherence ;;
                esac)"
            done
        else
            case "$feature" in
                ollama)  status_ollama ;;
                graph)   status_graph ;;
                goal)    status_goal ;;
                soul)    status_soul ;;
                council) status_council ;;
                coherence) status_coherence ;;
                *) err "unknown feature: $feature"; exit 2 ;;
            esac
        fi
        ;;
    list)
        echo "Features: ollama graph goal soul council coherence"
        ;;
    -h|--help|"")
        sed -n '4,24p' "$0" | sed 's/^# //; s/^#//'
        ;;
    *)
        err "unknown subcommand: $1"
        exit 2
        ;;
esac
