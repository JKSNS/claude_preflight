#!/usr/bin/env bash
# anti-forgetting-probe.sh - measure whether a project's "big picture" survives
# in maintained artifacts: the architecture, decisions, open work, and the
# session-start reinjection mechanism that a model otherwise forgets across
# compaction (or in a native-memory-only session)
#
# Why this exists: the decision to keep the
# custom anti-forgetting bundle rests on the claim "native memory forgets the
# architecture/todos." This probe turns that claim into a number you can track
# and compare - run it before/after a compaction, or against a native-only
# baseline, to see what each one retains
#
# The must-survive set: architecture spine · recorded decisions · open work ·
# active proposals · the reinjection mechanism itself
#
# Usage:
#   anti-forgetting-probe.sh            # human-readable coverage report
#   anti-forgetting-probe.sh --json     # machine-readable
# Exit 0 if coverage complete, 1 if any gap
set -uo pipefail

PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_DIR"

JSON=0
[ "${1:-}" = "--json" ] && JSON=1

PRESENT=0; TOTAL=0
# "name|status|detail"
RESULTS=()

probe() {
    local name="$1" status="$2" detail="$3"
    TOTAL=$((TOTAL + 1))
    [ "$status" = "ok" ] && PRESENT=$((PRESENT + 1))
    RESULTS+=("${name}|${status}|${detail}")
}

# 1. Architecture spine - present AND populated (a template stub doesn't count)
arch=""
[ -f docs/ARCHITECTURE.md ] && arch="docs/ARCHITECTURE.md"
[ -z "$arch" ] && [ -f ARCHITECTURE.md ] && arch="ARCHITECTURE.md"
if [ -z "$arch" ]; then
    probe architecture_spine gap "no ARCHITECTURE.md"
elif grep -qiE "replace this (section|stub)|<one (sentence|paragraph)>|<component>|<what must be true" "$arch"; then
    probe architecture_spine gap "$arch present but unpopulated (template stub)"
else
    probe architecture_spine ok "$arch ($(wc -l < "$arch" | tr -d ' ') lines)"
fi

# 2. Recorded decisions - ADRs (the *why*, which evaporates first)
adr_dir=""
for d in methodology/decisions docs/decisions governance/decisions; do
    [ -d "$d" ] && { adr_dir="$d"; break; }
done
adr=0
[ -n "$adr_dir" ] && adr=$(find "$adr_dir" -maxdepth 1 -name '[0-9]*.md' ! -name '0000-*' 2>/dev/null | wc -l | tr -d ' ')
if [ "$adr" -gt 0 ]; then probe decisions ok "$adr ADR(s) in $adr_dir"; else probe decisions gap "no ADRs recorded"; fi

# 3. Open work - what's in flight / todo (forgotten across sessions)
if [ -f MILESTONES.md ] && grep -qiE 'status:|acceptance|^\s*[-*] ' MILESTONES.md 2>/dev/null; then
    probe open_work ok "MILESTONES.md"
elif [ -f STATUS.md ] || [ -f PLAN.md ] || [ -f TODO.md ] || [ -f WORKING_ON.md ]; then
    probe open_work ok "status/plan/todo surface present"
else
    probe open_work gap "no MILESTONES/STATUS/PLAN/TODO surface"
fi

# 4. Active proposals - the design pipeline
if ls governance/proposals/*.md >/dev/null 2>&1; then
    probe proposals ok "$(ls governance/proposals/*.md 2>/dev/null | wc -l | tr -d ' ') proposal(s)"
else
    probe proposals gap "no governance/proposals/"
fi

# 5. Reinjection mechanism - what re-confronts the agent with the big picture
#    after compaction. Mechanism presence is the floor; freshness if locatable
if [ -x scripts/session/compile-session-start.sh ]; then
    bfile=""
    for c in .agent/session-start.md .agent/SESSION_START.md .agent/context-pack.md; do
        [ -f "$c" ] && { bfile="$c"; break; }
    done
    if [ -n "$bfile" ]; then
        age=$(python3 -c "import os,time;print(int((time.time()-os.path.getmtime('$bfile'))/86400))" 2>/dev/null || echo 99)
        if [ "$age" -le 7 ]; then probe reinjection ok "compile-session-start.sh + $bfile (${age}d)"; else probe reinjection gap "bundle stale: $bfile (${age}d)"; fi
    else
        probe reinjection ok "compile-session-start.sh present (bundle regenerated at session start)"
    fi
else
    probe reinjection gap "no session-start reinjection mechanism"
fi

# --- Report ---
SCORE="${PRESENT}/${TOTAL}"
PCT=$(( PRESENT * 100 / TOTAL ))

if [ "$JSON" = "1" ]; then
    python3 - "$PRESENT" "$TOTAL" "$PCT" "${RESULTS[@]}" <<'PY'
import json, sys
present, total, pct = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
probes = []
for raw in sys.argv[4:]:
    name, status, detail = raw.split("|", 2)
    probes.append({"probe": name, "status": status, "detail": detail})
print(json.dumps({
    "coverage": f"{present}/{total}",
    "pct": pct,
    "complete": present == total,
    "probes": probes,
}, indent=2))
PY
    [ "$PRESENT" -eq "$TOTAL" ] && exit 0 || exit 1
fi

echo ""
echo "Anti-forgetting artifact-presence: ${SCORE} (${PCT}%)"
echo "  (checks the anti-forgetting ARTIFACTS exist + are populated - necessary scaffolding,"
echo "   NOT a behavioral test of post-compaction recall; presence is gameable by populating files)"
echo ""
for r in "${RESULTS[@]}"; do
    IFS='|' read -r name status detail <<< "$r"
    if [ "$status" = "ok" ]; then printf "  [\033[0;32mOK\033[0m]  %-20s %s\n" "$name" "$detail"
    else printf "  [\033[1;33mGAP\033[0m] %-20s %s\n" "$name" "$detail"; fi
done
echo ""
if [ "$PRESENT" -eq "$TOTAL" ]; then
    echo -e "\033[0;32mAll anti-forgetting artifacts present + populated (scaffolding for retention - not proof of recall).\033[0m"
    exit 0
else
    echo -e "\033[1;33m$((TOTAL - PRESENT)) gap(s) - these are what a fresh/compacted session would lose.\033[0m"
    exit 1
fi
