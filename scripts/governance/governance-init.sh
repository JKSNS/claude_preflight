#!/usr/bin/env bash
# governance-init.sh - Scaffold the governance layer into a project
#
# Copies templates from the claude_preflight bundle into the current project:
#   docs:     governance/CONSTITUTION.md, GOVERNANCE.md, AGENTS.md, ...
#   memory:   memory/inbox.md, memory/index.md, memory/{active,promoted,...}/
#   policy:   governance/policy/cedar/*.cedar
#   config:   .agent/{project-tier,review-gates,audit-agents}.yaml
#
# Idempotent. Skips files that already exist unless --force is passed
#
# Usage:
#   ./scripts/governance/governance-init.sh             # install missing files
#   ./scripts/governance/governance-init.sh --force     # overwrite existing files
#   ./scripts/governance/governance-init.sh --tier 2    # set the tier in .agent/project-tier.yaml
set -uo pipefail

PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_DIR"

FORCE=false
TIER=""
for arg in "$@"; do
    case "$arg" in
        --force) FORCE=true ;;
        --tier) shift; TIER="${1:-}" ;;
        --tier=*) TIER="${arg#--tier=}" ;;
    esac
done

# Resolve the bundle directory. Prefer a sibling install of claude_preflight,
# then the preflight home variable, then a checkout under /tmp
locate_bundle() {
    local candidates=(
        "${PREFLIGHT_HOME:-}"
        "${HOME}/.claude/preflight-bundle"
        "/tmp/claude_preflight"
        "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/../.."
    )
    for c in "${candidates[@]}"; do
        [ -z "$c" ] && continue
        if [ -d "$c/governance/templates" ] && [ -d "$c/governance/policy" ]; then
            echo "$c"
            return 0
        fi
    done
    return 1
}

BUNDLE="$(locate_bundle || true)"
if [ -z "$BUNDLE" ]; then
    echo "governance-init: cannot locate the claude_preflight bundle." >&2
    echo "  Set PREFLIGHT_HOME, or clone https://github.com/JKSNS/claude_preflight to /tmp/claude_preflight" >&2
    exit 2
fi

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
ok()   { echo -e "  ${GREEN}[OK]${NC} $*"; }
skip() { echo -e "  ${YELLOW}[SKIP]${NC} $*"; }
log()  { echo -e "${CYAN}[govern]${NC} $*"; }

install_file() {
    local src="$1" dst="$2"
    if [ ! -e "$src" ]; then return 0; fi
    local dir; dir="$(dirname "$dst")"
    mkdir -p "$dir"
    if [ -e "$dst" ] && [ "$FORCE" = false ]; then
        skip "$dst (exists; --force to overwrite)"
        return 0
    fi
    if cp -R "$src" "$dst" 2>/dev/null; then
        ok "$dst"
    else
        echo "  install failed: $dst" >&2
    fi
}

log "Installing governance into $PROJECT_DIR  (tier ${TIER:-1})"

# Snapshot before --force overwrites any local edits to canonical docs
if [ "$FORCE" = true ] && [ -x scripts/governance/snapshot.sh ]; then
    ./scripts/governance/snapshot.sh create --trigger governance-init-force >/dev/null
    echo "  [snapshot] state captured before --force overwrite"
fi

# Tier 0 is the minimum-viable scaffold: 4 files. Tier 1+ adds the rest
# This avoids dumping 30 placeholder files into projects that just want
# basic doctrine
TIER_FOR_INSTALL="${TIER:-1}"

# Always install (every tier)
install_file "$BUNDLE/governance/templates/CONSTITUTION.md"           "governance/CONSTITUTION.md"
install_file "$BUNDLE/governance/templates/AGENTS.md"                 "governance/AGENTS.md"

# Tier 1+: full doctrine + governance lifecycle
if [ "$TIER_FOR_INSTALL" != "0" ]; then
    install_file "$BUNDLE/governance/templates/GOVERNANCE.md"             "governance/GOVERNANCE.md"
    install_file "$BUNDLE/governance/templates/INTERACTION_STANDARDS.md"  "governance/INTERACTION_STANDARDS.md"
    install_file "$BUNDLE/governance/templates/ANTI_PATTERNS.md"          "governance/ANTI_PATTERNS.md"
    install_file "$BUNDLE/governance/templates/PROJECT_MEMORY_CONTRACT.md" "governance/PROJECT_MEMORY_CONTRACT.md"
    install_file "$BUNDLE/governance/templates/PROMOTION_QUEUE.md"        "governance/PROMOTION_QUEUE.md"
    install_file "$BUNDLE/governance/templates/policy-map.md"             "governance/policy-map.md"
    install_file "$BUNDLE/governance/templates/idea_log.md"               "governance/idea_log.md"
fi

# Memory tree
install_file "$BUNDLE/governance/templates/memory/inbox.md"   "memory/inbox.md"
install_file "$BUNDLE/governance/templates/memory/index.md"   "memory/index.md"
for sub in active promoted stale rejected; do
    mkdir -p "memory/$sub"
    [ -e "memory/$sub/.gitkeep" ] || touch "memory/$sub/.gitkeep"
done

# Amendments
mkdir -p "governance/amendments"
[ -e "governance/amendments/.gitkeep" ] || touch "governance/amendments/.gitkeep"

# .agent config - tier-aware. project-tier.yaml is always installed; the
# review-gates / audit-agents files only matter once you have policies and
# audits, so they're tier 1+
install_file "$BUNDLE/governance/templates/.agent/project-tier.yaml"  ".agent/project-tier.yaml"
if [ "$TIER_FOR_INSTALL" != "0" ]; then
    install_file "$BUNDLE/governance/templates/.agent/review-gates.yaml"  ".agent/review-gates.yaml"
    install_file "$BUNDLE/governance/templates/.agent/audit-agents.yaml"  ".agent/audit-agents.yaml"
fi

# Policies + tests + runtime scripts: tier 1+ only. Tier 0 is "doctrine only"
if [ "$TIER_FOR_INSTALL" != "0" ]; then
    # Policies + tests
    # Cedar is the sole engine (ADR 0006). This replaced an older copy of
    # governance/policy/*.rego (purged in ADR 0006) that scaffolded an empty policy/
    # dir into the target repo. Copy the live cedar bundle
    mkdir -p governance/policy/cedar
    for src in "$BUNDLE/governance/policy/cedar/"*; do
        [ -f "$src" ] || continue
        install_file "$src" "governance/policy/cedar/$(basename "$src")"
    done

    # Runtime scripts. governance-init must be self-sufficient: users who
    # scaffold governance manually (without going through install.sh) still
    # need agent-gate, governance-check, memory-promote, etc. to work
    mkdir -p scripts
    for s in agent-gate.sh governance-check.sh memory-promote.sh adversarial-audit.sh \
             cross-project-ingest.sh session-synthesize.sh govern-onboard.sh \
             context-pack.sh snapshot.sh project-ingest.sh idea-log.sh council.sh; do
        install_file "$BUNDLE/scripts/$s" "scripts/$s"
    done

    # Onboarding question bank (read by govern-onboard.sh)
    mkdir -p governance/onboarding
    install_file "$BUNDLE/governance/onboarding/questions.md" "governance/onboarding/questions.md"
fi

# Audit findings tree (tier 1+)
if [ "$TIER_FOR_INSTALL" != "0" ]; then
    mkdir -p audits/findings audits/playbooks audits/reports
    for state in open accepted rejected false-positives; do
        f="audits/findings/${state}.md"
        [ -e "$f" ] || printf "# %s findings\n\n> Append findings as they arrive from scripts/governance/adversarial-audit.sh.\n" "$state" > "$f"
    done

    # Adversarial audit playbooks (referenced from .agent/audit-agents.yaml)
    for pb in devil-advocate.md security-auditor.md regression-hunter.md; do
        install_file "$BUNDLE/governance/templates/audits/playbooks/$pb" "audits/playbooks/$pb"
    done

    # Council playbooks (used by scripts/governance/council.sh for high-stakes decision audits)
    mkdir -p audits/playbooks/council governance/councils
    for cpb in contrarian.md first-principles.md expansionist.md outsider.md executor.md peer-review.md chairman.md; do
        install_file "$BUNDLE/governance/templates/audits/playbooks/council/$cpb" "audits/playbooks/council/$cpb"
    done
fi

# Stamp the tier (if --tier was passed) BEFORE scaffolding tier-gated docs,
# so the tier check below sees the requested tier
if [ -n "$TIER" ] && [ -f .agent/project-tier.yaml ]; then
    if command -v python3 >/dev/null 2>&1; then
        python3 - "$TIER" <<'PY'
import sys, re, pathlib
tier = sys.argv[1]
p = pathlib.Path(".agent/project-tier.yaml")
text = p.read_text()
new = re.sub(r"^tier:.*$", f"tier: {tier}", text, count=1, flags=re.M)
p.write_text(new)
print(f"  set tier: {tier}")
PY
    fi
fi

# Standard project docs. Only scaffold what's missing; never overwrite. Tier
# gates which docs are scaffolded: tier 0/1 get the basics; tier 2+ also gets
# the risks doc and the threat model
mkdir -p docs
TIER_INSTALLED="${TIER:-1}"
if [ -f .agent/project-tier.yaml ]; then
    TIER_INSTALLED="$(awk -F': *' '/^tier:/ {print $2; exit}' .agent/project-tier.yaml | tr -d '"' | tr -d ' ')"
    [ -z "$TIER_INSTALLED" ] && TIER_INSTALLED="1"
fi

scaffold_doc() {
    # Warn loudly when a referenced template source is missing. A silent
    # no-op here used to hide templates that weren't shipped with their callers
    if [ ! -f "$1" ]; then
        echo "[govern-init] WARN: missing template source: $1 (target: $2 not scaffolded)" >&2
        return 0
    fi
    local src="$1" dst="$2"
    if [ -e "$dst" ]; then
        skip "$dst (exists)"
        return
    fi
    if [ -f "$src" ]; then
        cp "$src" "$dst" && ok "$dst"
    fi
}

scaffold_doc "$BUNDLE/governance/templates/docs/STATUS.md"        "STATUS.md"
scaffold_doc "$BUNDLE/governance/templates/docs/PLAN.md"          "PLAN.md"
scaffold_doc "$BUNDLE/governance/templates/docs/ARCHITECTURE.md"  "docs/ARCHITECTURE.md"

if [ "$TIER_INSTALLED" -ge 2 ] 2>/dev/null; then
    scaffold_doc "$BUNDLE/governance/templates/docs/RISKS.md"        "docs/RISKS.md"
    scaffold_doc "$BUNDLE/governance/templates/docs/THREAT_MODEL.md" "docs/THREAT_MODEL.md"
fi

# Methodology tree (project-root, broader-doctrine layer) + top-level living
# docs. Distinct from governance/: methodology/CONSTITUTION.md is the
# first-read project doctrine ("what the project is"); governance/CONSTITUTION.md
# is the agent rule-of-law ("what an agent may do"). Two scopes, two files
#
# Tier 0: only the absolute minimum (methodology/CONSTITUTION.md + the two
# living docs an agent needs to know what's in flight). Tier 1+: full set
mkdir -p methodology
scaffold_doc "$BUNDLE/governance/templates/methodology-tree/CONSTITUTION.md" "methodology/CONSTITUTION.md"
scaffold_doc "$BUNDLE/governance/templates/WORKING_ON.md"                   "WORKING_ON.md"
scaffold_doc "$BUNDLE/governance/templates/TODO.md"                         "TODO.md"

if [ "$TIER_INSTALLED" != "0" ] 2>/dev/null; then
    scaffold_doc "$BUNDLE/governance/templates/methodology-tree/PRINCIPLES.md" "methodology/PRINCIPLES.md"
    scaffold_doc "$BUNDLE/governance/templates/methodology-tree/PROTOCOLS.md"  "methodology/PROTOCOLS.md"
    scaffold_doc "$BUNDLE/governance/templates/OPERATOR_QUEUE.md"             "OPERATOR_QUEUE.md"
    scaffold_doc "$BUNDLE/governance/templates/SESSION_LOG.md"                "SESSION_LOG.md"
    scaffold_doc "$BUNDLE/governance/templates/UPSTREAM.md"                   "UPSTREAM.md"
    scaffold_doc "$BUNDLE/governance/templates/COMPLETED.md"                  "COMPLETED.md"
    scaffold_doc "$BUNDLE/governance/templates/UNIVERSAL_PATTERNS.md"         "UNIVERSAL_PATTERNS.md"
    mkdir -p .agent
    scaffold_doc "$BUNDLE/governance/templates/.agent/action-tiers.yaml"      ".agent/action-tiers.yaml"

    # Methodology subtrees, one per dir in the loop below. Each gets
    # its README explaining the format, plus a .gitkeep so empty dirs ship
    for sub in insights decisions retrospectives; do
        mkdir -p "methodology/$sub"
        [ -e "methodology/$sub/.gitkeep" ] || touch "methodology/$sub/.gitkeep"
        scaffold_doc "$BUNDLE/governance/templates/methodology-tree/$sub/README.md" "methodology/$sub/README.md"
    done
    # ADR template lives under decisions/
    scaffold_doc "$BUNDLE/governance/templates/methodology-tree/decisions/0000-template.md" "methodology/decisions/0000-template.md"
fi

# README.md gets a minimal stub only if there's no README at all. A real
# README belongs to the project owner and is left alone
if [ ! -f README.md ] && [ ! -f README.rst ] && [ ! -f README ]; then
    PROJ="$(basename "$PROJECT_DIR")"
    cat > README.md <<EOF
# $PROJ

> Replace this stub with a real description.

## Governance

This project follows the agentic governance layer. See:

- \`governance/CONSTITUTION.md\` - project doctrine
- \`governance/AGENTS.md\` - agent behavior contract
- \`governance/policy-map.md\` - rule → enforcement table
- \`docs/ARCHITECTURE.md\` - how this system is built
- \`STATUS.md\` - what is true now
- \`PLAN.md\` - what's planned next

Run \`./scripts/governance/governance-check.sh\` to audit governance state.
EOF
    ok "README.md (stub)"
fi

# Make .gitignore aware of audit logs
if [ -f .gitignore ]; then
    for entry in "audits/reports/" "audits/findings/.lock"; do
        grep -qF "$entry" .gitignore 2>/dev/null || echo "$entry" >> .gitignore
    done
fi

log "Governance scaffolded."

# Auto-run the project ingest. This is what stops the agent from drafting
# CONSTITUTION.md from session context. The ingest report at
# .agent/project-ingest.md is the agent's required reading before drafting
# any doctrine in this project
if [ -x scripts/governance/project-ingest.sh ]; then
    log "Building project ingest (every .md, knowledge graph, memory) ..."
    ./scripts/governance/project-ingest.sh --quiet >/dev/null 2>&1
    if [ -f .agent/project-ingest.md ]; then
        ok ".agent/project-ingest.md ready ($(wc -l < .agent/project-ingest.md) lines)"
        ok "AGENTS: read this BEFORE drafting any governance doc"
    fi
fi

echo ""
echo "  Next:"
echo "    Read   .agent/project-ingest.md          (REQUIRED before drafting CONSTITUTION/AGENTS/etc.)"
echo "    Run    ./scripts/governance/governance-check.sh     (audit governance state)"
echo "    Run    ./scripts/governance/memory-promote.sh       (walk the promotion queue)"
echo "    Run    ./scripts/measure/self-test.sh             (golden suites - the Cedar gate regression guard)"
echo ""
