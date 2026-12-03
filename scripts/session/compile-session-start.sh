#!/usr/bin/env bash
# compile-session-start.sh - generate the session-start bundle
#
# Compiles a token-budgeted bundle containing mission, doctrine,
# active-state snapshot, constraints, and a next-action decision tree
# Loaded by hooks/session-start-prime.sh at every SessionStart event
# (including post-compact resume)
#
# Design goals:
#   1. Token budget: target ~12K, hard cap ~15K
#   2. Idempotent: running twice produces the same bundle if state unchanged
#   3. Sourced from live state, not snapshots: the working-on and task lists,
#      the completed log, open audit findings, the memory index and git log
#   4. Compaction as injection: the bundle reflects the current state so the
#      post-compact agent is sharper than the pre-compact one, not duller
#
# Output: prints the bundle to stdout (caller decides where it lands)

set -uo pipefail

cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)" || exit 1

# Auto-memory lives under a per-project slug derived from the project's absolute path
# Derive it (same rule as project-ingest.sh) and don't hardcode one machine's slug:
# a hardcoded slug silently empties Section 4 on every other host, which breaks
# the anti-forgetting half of the product without any error
# Claude Code's project-slug rule maps both '/' and '_' to '-', so a repo named
# claude_preflight lives under '-home-me-claude-preflight'. Converting only '/'
# yields a slug that never resolves
PROJECT_SLUG="-$(pwd | sed 's|^/||; s|[/_]|-|g')"
MEMORY_DIR="${PREFLIGHT_MEMORY_DIR:-$HOME/.claude/projects/${PROJECT_SLUG}/memory}"

TIMESTAMP="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# --- Mission (from constitution, head only) ---
MISSION_FILE=""
[ -f governance/CONSTITUTION.md ] && MISSION_FILE="governance/CONSTITUTION.md"
[ -z "$MISSION_FILE" ] && [ -f methodology/CONSTITUTION.md ] && MISSION_FILE="methodology/CONSTITUTION.md"
[ -z "$MISSION_FILE" ] && [ -f governance/templates/CONSTITUTION.md ] && MISSION_FILE="governance/templates/CONSTITUTION.md"

# --- Counts for the at-a-glance ---
# grep -c prints "0" on no matches but exits 1 - `|| echo 0` would
# duplicate the output. Just discard the exit code and accept grep's printed 0
count_lines() {
    if [ -f "$1" ]; then
        wc -l < "$1" 2>/dev/null | tr -d ' '
    else
        echo 0
    fi
}
count_h2() {
    if [ -f "$1" ]; then
        local n
        n=$(grep -cE '^## ' "$1" 2>/dev/null || true)
        echo "${n:-0}"
    else
        echo 0
    fi
}

OPEN_AUDITS=$(count_h2 audits/findings/open.md)
COMPLETED_LINES=$(count_lines COMPLETED.md)
MEMORY_LINES=$(count_lines "$MEMORY_DIR/MEMORY.md")

# --- Token-budget bookkeeping (approx, 4 chars/token) ---
echo "# SESSION_START - methodology-genome bundle"
echo ""
echo "_Generated $TIMESTAMP by scripts/session/compile-session-start.sh._"
echo "_Bundle target: 12K tokens (~48KB). Hard cap: 15K. Loaded at every SessionStart including post-compact resume._"
echo ""

# === Section 0: active persona (if SOUL.md is present) ===
# The persona is shown in every session, not silently active. Section 0
# names the active persona so the agent and user both see what's in effect
if [ -f SOUL.md ] && [ -x scripts/extras/soul.sh ]; then
    PERSONA_NAME="$(./scripts/extras/soul.sh current 2>/dev/null)"
    if [ -n "$PERSONA_NAME" ] && [ "$PERSONA_NAME" != "none" ]; then
        echo "## 0. ACTIVE PERSONA: $PERSONA_NAME"
        echo ""
        echo "_From \`SOUL.md\`. Toggle/clear via \`./scripts/extras/soul.sh\`. Persona is in effect for the entire session._"
        echo ""
        # Embed SOUL.md content (without HTML comment headers) so the
        # persona instructions are LITERALLY in the agent's context
        # awk handles both multi-line and single-line `<!--...-->` blocks
        # (sed's address range mishandles single-line matches)
        awk 'BEGIN{in_c=0} /<!--/{in_c=1} in_c{if(/-->/){in_c=0; next} else {next}} {print}' SOUL.md \
            | sed '/^$/N;/^\n$/D'
        echo ""
    fi
fi

# === SECTION 1: MISSION ===
echo "## 1. Mission (load-bearing - read first)"
echo ""
if [ -n "$MISSION_FILE" ]; then
    echo "_From \`$MISSION_FILE\` (first 20 lines):_"
    echo ""
    head -n 20 "$MISSION_FILE" | sed 's/^/> /'
    echo ""
fi

# === SECTION 1b: ARCHITECTURE (design spine - anti-forgetting for system design) ===
# Coherence layer: re-confront the maintained design spine every
# session/compaction so the system architecture survives, not just the feature
# task-context. This is the fix for "great at features, loses the bigger picture":
# without reinjection the spine is a doc the agent forgets; with it, every feature
# change is reconciled against the subsystem map + invariants
ARCH_SPINE=""
[ -f docs/ARCHITECTURE.md ] && ARCH_SPINE="docs/ARCHITECTURE.md"
[ -z "$ARCH_SPINE" ] && [ -f ARCHITECTURE.md ] && ARCH_SPINE="ARCHITECTURE.md"
if [ -n "$ARCH_SPINE" ]; then
    echo "## 1b. Architecture (design spine - reconcile every feature against this)"
    echo ""
    echo "_From \`$ARCH_SPINE\` - the subsystem map + invariants. Before adding or changing a feature: locate it here, check the invariants it must preserve, and update the spine in the SAME change if the design moved (dogfood-inversion). A coherence-gate failure means this step was skipped._"
    echo ""
    head -n 60 "$ARCH_SPINE"
    echo ""
fi

# === SECTION 2: DOCTRINE (binding rules + invariants) ===
echo "## 2. Doctrine (binding - non-negotiable)"
echo ""
echo "- **Constitution authority order**: governance/CONSTITUTION → methodology/CONSTITUTION → PRINCIPLES → PROTOCOLS → ADRs → templates → memory."
echo "- **Strict-class never-self-approve**: CONSTITUTION.md, AGENTS.md, governance/policy/cedar/*, ~/.claude/settings.json, lockfiles. Human approval is the marker mechanism (\`touch .agent/.gate-approve\`)."
echo "- **Implicit-action gap**: research/adopt tasks must complete the implied integration chain - never stop at \"here's what I found.\""
echo "- **Persistence over blocked**: never declare blocked at first missing dependency; install the toolchain, build from source, exhaust deferred tools."
echo "- **Consolidate orchestration**: extend ONE canonical runner (\`scripts/extras/wave.sh\`); no /tmp/phase_*.py one-offs."
echo "- **Pair-with-codex default**: don't ship non-trivial decisions solo. Working invocation: \`cat <file> | codex exec -\` (NOT \`codex review --quiet\`)."
echo "- **Compaction-as-INJECTION** (NEW 2026-05-16): every compaction must produce a SHARPER post-compact agent. If a session ends with the post-compact agent more confused, the bundle has failed."
echo "- **Continuation Contract**: non-trivial completions emit 6-field contract (Goal / Evidence gathered / Next warranted action / Did I take it? / Stop condition met / Residual risks). Stop hook enforces."
echo ""

# === SECTION 2b: engineering-default invocation triggers ===
# The model knows these disciplines (TDD, experiments, bisection, etc.) but
# doesn't reach for them under pressure
# after compaction. These are the triggers, not the theory. Keep terse:
# every line earns its tokens
echo "## 2b. Engineering defaults - invocation triggers (when to fire each discipline)"
echo ""
echo "**META-TRIGGER** (subsumes TDD + experiments + regressions + pre-merge):"
echo "> Before changing behavior, define the **invariant being protected** and the **evidence that will prove the change worked**. - Codex 2026-05-16"
echo ""
echo "Specific triggers:"
echo "- **TDD invocation**: behavioral change → write/identify the failing test FIRST (skip for mechanical changes - renames, formatters, vendor bumps)."
echo "- **Experiment design**: state hypothesis + null + measurement + threshold BEFORE running. Document verdict in same commit as experiment."
echo "- **Bisect over guess**: CI red or behavior wrong → \`git bisect\` before pattern-matching a cause."
echo "- **Smallest reproducer**: a bug is not understood until it triggers in <10 lines."
echo "- **Counter-example test**: every bug fix lands with a test that failed before the fix."
echo "- **Surface-area minimization**: prefer subtraction over addition; cuts have no regression risk."
echo "- **Time-box spikes**: any \"spike\" gets an explicit limit; at the limit, ship or report finding/blocker - no silent extension."
echo "- **Pre-merge invariant**: tests + secrets-scan + lint + parity ALL green. No exceptions; no \"we'll fix the test later.\""
echo "- **Alignment check**: after long runs, ambiguity, or 30+ min on a thread → restate the goal and the immediate next step before continuing."
echo "- **State assumptions before irreversible/broad changes** (codex): name them so they can be challenged before they're load-bearing."
echo "- **Prefer observed evidence over architectural intent** (codex): the code's actual behavior beats what we meant it to do."
echo "- **Preserve the failing signal until the fix is verified** (codex): don't delete the bug-reproducer until you've confirmed the fix on it."
echo "- **If tests are skipped or impossible, state the residual risk explicitly** (codex): silent skip = pretending coverage we don't have."
echo "- **Don't widen scope without naming the tradeoff** (codex): scope creep masks failure cost in the noise of unrelated changes."
echo ""

# === SECTION 3: active state snapshot ===
echo "## 3. Active state (right now)"
echo ""
echo "| Signal | Value |"
echo "|---|---|"
echo "| Date | $TIMESTAMP |"
echo "| Open audit findings | $OPEN_AUDITS |"
echo "| COMPLETED.md lines | $COMPLETED_LINES |"
echo "| Memory entries (MEMORY.md lines) | $MEMORY_LINES |"
echo ""

# WORKING_ON.md head - most recent in-flight work
if [ -f WORKING_ON.md ]; then
    echo "### WORKING_ON.md (head)"
    echo ""
    head -n 30 WORKING_ON.md | sed 's/^/    /'
    echo ""
fi

# Last 5 COMPLETED.md receipts - what just shipped
# The header is always emitted. The completed log may not exist in a fresh project, and
# gating the whole section on it made the bundle silently lose a pinned section and fail
# self-test. State the absence instead of hiding it
echo "### Last 5 COMPLETED.md receipts (one-line each)"
echo ""
if [ -f COMPLETED.md ]; then
    grep -E '^### ' COMPLETED.md | head -5 | sed 's/^### /- /'
else
    echo "- _(no COMPLETED.md in this project - no shipped-work receipts to show)_"
fi
echo ""

# Open audits
if [ -f audits/findings/open.md ] && [ "$OPEN_AUDITS" -gt 0 ]; then
    echo "### Open audit findings"
    echo ""
    head -n 50 audits/findings/open.md | sed 's/^/    /'
    echo ""
else
    echo "### Open audit findings: NONE (triaged through 2026-05-16)"
    echo ""
fi

# === SECTION 3b: active milestones (goal-tracking, cross-session) ===
# Milestones are persistent goals. The active milestone
# is what this session should advance. Read by Section 6 step 1
# A project without MILESTONES.md still gets the NONE marker, so a post-compact agent
# sees that no milestone is set instead of not seeing the section at all. milestone.sh
# isn't called then, because it would create the file
if [ -x scripts/extras/milestone.sh ]; then
    ACTIVE_MS=""
    if [ -f MILESTONES.md ]; then
        ACTIVE_MS="$(./scripts/extras/milestone.sh active 2>/dev/null)"
    fi
    if [ -n "$ACTIVE_MS" ]; then
        echo "### Active milestones (your work this session advances these)"
        echo ""
        printf '%s\n' "$ACTIVE_MS" | sed 's/^/    /'
        echo ""
    else
        echo "### Active milestones: NONE"
        echo "_Create one with \`./scripts/extras/milestone.sh new \"<name>\" \"<acceptance>\"\` or \`/goal\`._"
        echo ""
    fi
fi

# === SECTION 4: CONSTRAINTS (memory - index + binding rule BODIES) ===
# A rule that's referenced but not loaded gets forgotten
# Ingestion != application, but an un-ingested rule can't even be applied. So load
# the BODIES of binding rules (feedback + user memories) in full, not just the
# one-line index - the rule TEXT is resident every session and every compaction
echo "## 4. Constraints (binding rules - full text)"
echo ""
MEMORY_INDEX="$MEMORY_DIR/MEMORY.md"
if [ ! -d "$MEMORY_DIR" ]; then
    # Loud, not silent. An empty Section 4 used to look identical to "this project has no
    # constraints yet", which is the worst possible failure for a binding-rules section
    echo "_No auto-memory directory found at \`$MEMORY_DIR\`._"
    echo "_Section 4 is EMPTY: no binding rules were re-injected this session._"
    echo "_If this project has memories elsewhere, set \`PREFLIGHT_MEMORY_DIR\`._"
    echo ""
fi
if [ -f "$MEMORY_INDEX" ]; then
    echo "_Index:_"
    sed 's/^/    /' "$MEMORY_INDEX"
    echo ""
fi
if [ -d "$MEMORY_DIR" ]; then
    for f in "$MEMORY_DIR"/feedback_*.md "$MEMORY_DIR"/user_*.md; do
        [ -f "$f" ] || continue
        echo "### $(basename "$f" .md)"
        # Strip YAML frontmatter (--- ... ---); print the rule body only
        awk 'BEGIN{fm=0} /^---[[:space:]]*$/{fm++; next} fm>=2{print}' "$f" | sed '/^$/N;/^\n$/D'
        echo ""
    done
fi
echo ""

# === SECTION 5: active files (last 5 sessions edited) ===
echo "## 5. Active files (most recently edited, git log last 50)"
echo ""
git log --name-only --pretty=format: -n 50 2>/dev/null | grep -v '^$' | sort -u | head -20 | sed 's/^/    - /'
echo ""

# === SECTION 5b: user directives (audit trail - "nothing forgotten") ===
# The session log is the record of every user message. Surface the last 5 here so
# the post-compact agent sees what the user has been asking for, not just
# what code has changed
if [ -f SESSION_LOG.md ]; then
    echo "## 5b. Recent user directives (SESSION_LOG.md head - last 5)"
    echo ""
    grep -E '^### ' SESSION_LOG.md 2>/dev/null | head -5 | sed 's/^### /- /'
    echo ""
fi

# === SECTION 6: next-action decision tree ===
echo "## 6. Next-action decision tree (read top-down; first match fires)"
echo ""
echo "1. **If the user just sent a message**: address it directly (overrides 2-6)."
echo "2. **If an Active milestone exists (see 3b)**: your work this session advances it. Pull subtasks from \`TODO.md\` or the milestone's acceptance criteria."
echo "3. **If \`audits/findings/open.md\` has entries**: triage them (each is a sitting potential bug)."
echo "4. **If \`WORKING_ON.md\` names an in-flight task**: continue it. Pull the Continuation Contract from the matching \`COMPLETED.md\` receipt if you need context."
echo "5. **If \`/continuum\` is registered as a cron + checkpoint file exists**: read the checkpoint, run the next step of the planned work."
echo "6. **Else**: read \`OPERATOR_QUEUE.md\` for pending human-input items; surface them or work the highest-priority pending task."
echo ""

# === SECTION 7: R/A/K CHECKLIST (read order on cold start) ===
echo "## 7. R / A / K checklist (when bundle alone isn't enough)"
echo ""
echo "- **R (Rules)**: \`governance/CONSTITUTION.md\`, \`governance/AGENTS.md\`, \`.agent/context-pack.md\` (or \`current.md\`)."
echo "- **A (Architecture)**: \`.agent/project-ingest.md\`. Regenerate via \`./scripts/governance/project-ingest.sh\` if older than 7 days."
echo "- **K (Knowledge)**: \`graphify-out/GRAPH_REPORT.md\` (if present); run \`graphify update .\` after non-trivial code edits."
echo ""

# === SECTION 8: pair-with-codex how-TO ===
echo "## 8. Pair-with-codex how-to"
echo ""
echo "- **Working invocation**: \`cat <file-or-diff> | codex exec -\`"
echo "- **NOT**: \`codex review --quiet\` (rejected by CLI v0.128) or \`codex review --uncommitted PROMPT\` (combo rejected)."
echo "- **When to fire**: any non-trivial policy change, architectural decision, new bypass-fix, doctrine edit."
echo "- **When to skip**: trivial fixes (single-line, scratch file, doc typo)."
echo "- **Integrate findings in same turn**: \"defensible but not proven right yet\" is the failure mode codex catches - don't ship before addressing."
echo ""

# === Section 10: pre-compact handoff ===
# If a handoff exists from PreCompact, surface it so post-compact agent sees
# the in-flight state, not only the last committed state. Structural
# extraction only: the handoff is a coarse pointer, not a summary
if [ -f .agent/last-session-handoff.md ]; then
    echo "## 10. Pre-compact handoff from previous session"
    echo ""
    cat .agent/last-session-handoff.md | sed 's/^/    /'
    echo ""
fi

# === SECTION 11: PROVENANCE ===
echo "## 9. Provenance"
echo ""
# placeholder
SIZE_BYTES=$(wc -c 2>/dev/null < /dev/null || true)
echo "Bundle compiled from:"
echo "- mission: \`$MISSION_FILE\` head"
echo "- doctrine: hard-coded invariants (synced from governance/templates/CONSTITUTION.md + methodology/PRINCIPLES.md)"
echo "- active state: WORKING_ON.md, COMPLETED.md (last 5), audits/findings/open.md"
echo "- constraints: $MEMORY_INDEX"
echo "- active files: \`git log --name-only -n 50\`"
echo ""
echo "_End SESSION_START._"
