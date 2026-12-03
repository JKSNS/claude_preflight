#!/usr/bin/env bash
# session-start-prime.sh - Claude Code SessionStart hook
#
# Fires at every fresh session (startup / resume / clear / compact). Injects a
# short briefing into the model's context so project rules survive context
# resets. The briefing is hard-capped at 8000 chars (well under the 10K-per-hook
# cap) and degrades gracefully when governance/graphify infrastructure is
# missing - the bundle ships into varied projects
#
# Slices:
#   1. Constitution head (governance/ then methodology/, else placeholder)
#   2. R/A/K first-action checklist with concrete file paths
#   3. At-a-glance counts (tier, candidates, findings, inbox, KG, ingest age, gate)
#   4. Optional "Resuming after compact" prefix when source == compact
#
# Exit 0 always - hook failure mustn't block session start
set -uo pipefail

INPUT="$(cat 2>/dev/null || true)"

# Parse session_id, source, cwd from stdin JSON. Tolerate missing fields
extract_field() {
    local field="$1"
    if command -v jq >/dev/null 2>&1; then
        printf '%s' "$INPUT" | jq -r --arg f "$field" '.[$f] // ""' 2>/dev/null
    else
        printf '%s' "$INPUT" | python3 -c "
import json, sys
try:
    d = json.loads(sys.stdin.read() or '{}')
    print(d.get('$field', '') or '')
except Exception:
    print('')
" 2>/dev/null
    fi
}

SESSION_ID="$(extract_field session_id)"
SOURCE="$(extract_field source)"
CWD="$(extract_field cwd)"

[ -z "$SESSION_ID" ] && SESSION_ID="unknown-$(date +%s)"
[ -z "$SOURCE" ] && SOURCE="startup"

# Bail to no-op (still emit valid JSON) if cwd is bogus
if [ -n "$CWD" ] && [ -d "$CWD" ]; then
    cd "$CWD" 2>/dev/null || true
fi

PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_DIR" 2>/dev/null || true

# Refresh context-pack if stale (> 6h) or missing. Synchronous - agents need
# a fresh pack before the briefing references it
PACK=""
for candidate in .agent/context-pack.md .agent/context-packs/current.md; do
    [ -f "$candidate" ] && PACK="$candidate" && break
done
if [ -x "./scripts/session/context-pack.sh" ]; then
    needs_refresh=true
    if [ -n "$PACK" ]; then
        # Older than 6h?
        if [ -z "$(find "$PACK" -mmin +360 -print 2>/dev/null)" ]; then
            needs_refresh=false
        fi
    fi
    if [ "$needs_refresh" = true ]; then
        ./scripts/session/context-pack.sh --quiet >/dev/null 2>&1 || true
        for candidate in .agent/context-pack.md .agent/context-packs/current.md; do
            [ -f "$candidate" ] && PACK="$candidate" && break
        done
    fi
fi

# --- slice helpers ---
shasum12() {
    local p="$1"
    [ -f "$p" ] || { echo "absent"; return; }
    sha256sum "$p" 2>/dev/null | cut -c1-12
}

human_age() {
    local p="$1" now mt diff
    [ -f "$p" ] || { echo "absent"; return; }
    now=$(date +%s)
    mt=$(stat -c %Y "$p" 2>/dev/null || stat -f %m "$p" 2>/dev/null || echo "$now")
    diff=$(( now - mt ))
    if   [ "$diff" -lt 3600 ];   then echo "$((diff/60))m ago"
    elif [ "$diff" -lt 86400 ];  then echo "$((diff/3600))h ago"
    else                              echo "$((diff/86400))d ago"
    fi
}

count_nonblank() {
    [ -f "$1" ] || { echo 0; return; }
    grep -cvE '^[[:space:]]*$' "$1" 2>/dev/null || echo 0
}

count_h2() {
    [ -f "$1" ] || { echo 0; return; }
    grep -cE '^## ' "$1" 2>/dev/null || echo 0
}

# Constitution head - try governance/ then methodology/
CONSTITUTION=""
if [ -f governance/CONSTITUTION.md ]; then
    CONSTITUTION="governance/CONSTITUTION.md"
elif [ -f methodology/CONSTITUTION.md ]; then
    CONSTITUTION="methodology/CONSTITUTION.md"
fi

# At-a-glance values
TIER="$(awk -F': *' '/^tier:/ {print $2; exit}' .agent/project-tier.yaml 2>/dev/null | tr -d '"' | tr -d ' ')"
[ -z "$TIER" ] && TIER="?"

CANDIDATES=$(count_nonblank governance/PROMOTION_QUEUE.md)
FINDINGS=$(count_h2 audits/findings/open.md)
INBOX=$(count_nonblank memory/inbox.md)

KG_NODES="?"; KG_EDGES="?"
if [ -f graphify-out/graph.json ] && command -v python3 >/dev/null 2>&1; then
    read -r KG_NODES KG_EDGES < <(python3 -c "
import json
try:
    g = json.load(open('graphify-out/graph.json'))
    n = len(g.get('nodes', []))
    e = len(g.get('edges', g.get('links', [])))
    print(n, e)
except Exception:
    print('?', '?')
" 2>/dev/null) || { KG_NODES="?"; KG_EDGES="?"; }
fi

INGEST_AGE="$(human_age .agent/project-ingest.md)"

GATE_STATUS="off"
if [ -f "$HOME/.claude/settings.json" ] && grep -q "pre-tool-policy-gate.sh" "$HOME/.claude/settings.json" 2>/dev/null; then
    GATE_STATUS="registered"
fi

PACK_SHA="$(shasum12 "${PACK:-/dev/null/missing}")"
INGEST_SHA="$(shasum12 .agent/project-ingest.md)"
KG_SHA="$(shasum12 graphify-out/graph.json)"

# --- build briefing ---
BRIEFING_FILE="$(mktemp 2>/dev/null || echo "/tmp/prime.$$")"
{
    if [ "$SOURCE" = "compact" ]; then
        echo "## Resuming after compact"
        echo ""
        # Best-effort: most-recent .synthesis.md other than this session
        SYNTH=""
        if [ -d .agent/sessions ]; then
            SYNTH="$(ls -t .agent/sessions/*.synthesis.md 2>/dev/null | grep -v "${SESSION_ID}\." | head -1)"
        fi
        if [ -n "$SYNTH" ] && [ -f "$SYNTH" ]; then
            echo "_From ${SYNTH}:_"
            echo ""
            head -30 "$SYNTH"
            echo ""
        else
            echo "Compact event - re-read the constitution before continuing in-flight work."
            echo ""
        fi
        echo "---"
        echo ""
    fi

    # --- Methodology-genome bundle (Wave A, 2026-05-16) ---
    # Inject the full methodology-genome bundle
    # at every SessionStart (including post-compact resume). The bundle is
    # the anti-amnesia primitive - without it, post-compact agents lose
    # context and drift. With it, compaction is a reset injection not decay
    if [ -x scripts/session/compile-session-start.sh ]; then
        scripts/session/compile-session-start.sh 2>/dev/null
        echo ""
        echo "---"
        echo ""
    fi

    echo "# Project briefing - $(basename "$PROJECT_DIR")"
    echo ""
    echo "_Source: ${SOURCE}. Session: ${SESSION_ID}. Generated by session-start-prime hook._"
    echo ""

    echo "## First action - R / A / K"
    echo ""
    echo "Before any tool call, satisfy this checklist:"
    echo ""
    echo "- **R (Rules)** - read \`governance/CONSTITUTION.md\`, \`governance/AGENTS.md\`, and \`.agent/context-pack.md\` (or \`.agent/context-packs/current.md\`) if present."
    echo "- **A (Architecture)** - read \`.agent/project-ingest.md\`. Regenerate via \`./scripts/governance/project-ingest.sh\` if older than 7 days."
    echo "- **K (Knowledge)** - read \`graphify-out/GRAPH_REPORT.md\` if present; otherwise run \`/graphify\` to build the graph."
    echo ""

    echo "## At a glance"
    echo ""
    echo "| Signal | Value |"
    echo "|---|---|"
    echo "| Tier | ${TIER} |"
    echo "| Open promotion candidates | ${CANDIDATES} |"
    echo "| Open audit findings | ${FINDINGS} |"
    echo "| Inbox depth | ${INBOX} |"
    echo "| KG nodes / edges | ${KG_NODES} / ${KG_EDGES} |"
    echo "| Project ingest age | ${INGEST_AGE} |"
    echo "| PreToolUse policy gate | ${GATE_STATUS} |"
    echo ""

    if [ -n "$CONSTITUTION" ]; then
        echo "## Constitution (head - first 40 lines of \`${CONSTITUTION}\`)"
        echo ""
        head -n 40 "$CONSTITUTION" | sed 's/^/    /'
        echo ""
    elif [ -f governance/templates/CONSTITUTION.md ]; then
        # Bundle-source self-reference: this repo SHIPS the template; downstream
        # projects activate it via /preflight govern. No constitution-missing
        # warning needed here
        echo "## Constitution"
        echo ""
        echo "(bundle-source repo - ships \`governance/templates/CONSTITUTION.md\` for downstream projects to activate)"
        echo ""
    else
        echo "## Constitution"
        echo ""
        echo "(no constitution found - run \`/preflight govern\`)"
        echo ""
    fi
} > "$BRIEFING_FILE"

# Hard cap at 8000 chars
BRIEFING_BYTES=$(wc -c < "$BRIEFING_FILE" 2>/dev/null || echo 0)
if [ "$BRIEFING_BYTES" -gt 8000 ]; then
    head -c 7950 "$BRIEFING_FILE" > "${BRIEFING_FILE}.cap"
    printf '\n... [truncated at 8000 chars]\n' >> "${BRIEFING_FILE}.cap"
    mv "${BRIEFING_FILE}.cap" "$BRIEFING_FILE"
fi

# --- emit JSON ---
if command -v jq >/dev/null 2>&1; then
    jq -n --rawfile ctx "$BRIEFING_FILE" \
        '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $ctx}}'
else
    BRIEFING_FILE="$BRIEFING_FILE" python3 -c "
import json, os
with open(os.environ['BRIEFING_FILE']) as f:
    ctx = f.read()
print(json.dumps({
    'hookSpecificOutput': {
        'hookEventName': 'SessionStart',
        'additionalContext': ctx,
    }
}))
"
fi

rm -f "$BRIEFING_FILE" 2>/dev/null || true

# --- write primed marker + prune old markers ---
SESSIONS_DIR=".agent/sessions"
mkdir -p "$SESSIONS_DIR" 2>/dev/null || true

# Pre-prune anything > 7d old
find "$SESSIONS_DIR" -maxdepth 1 -type f -name '*.primed' -mtime +7 -delete 2>/dev/null || true

MARKER="${SESSIONS_DIR}/${SESSION_ID}.primed"
TS="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
if command -v jq >/dev/null 2>&1; then
    jq -n \
        --arg ts "$TS" \
        --arg src "$SOURCE" \
        --arg pack "$PACK_SHA" \
        --arg ingest "$INGEST_SHA" \
        --arg kg "$KG_SHA" \
        '{ts:$ts, source:$src, pack_sha:$pack, ingest_sha:$ingest, kg_sha:$kg}' \
        > "$MARKER" 2>/dev/null || true
else
    TS="$TS" SOURCE="$SOURCE" PACK_SHA="$PACK_SHA" INGEST_SHA="$INGEST_SHA" KG_SHA="$KG_SHA" \
        python3 -c "
import json, os
print(json.dumps({
    'ts': os.environ['TS'],
    'source': os.environ['SOURCE'],
    'pack_sha': os.environ['PACK_SHA'],
    'ingest_sha': os.environ['INGEST_SHA'],
    'kg_sha': os.environ['KG_SHA'],
}))
" > "$MARKER" 2>/dev/null || true
fi

exit 0
