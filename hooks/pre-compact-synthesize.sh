#!/usr/bin/env bash
# pre-compact-synthesize.sh - Claude Code PreCompact hook
#
# Two responsibilities:
# (1) Pre-compact handoff: structural extraction from the in-flight transcript
#     into .agent/last-session-handoff.md, so the post-compact SessionStart
#     bundle (compile-session-start.sh) loads a fresher snapshot. It doesn't
#     interpret anything. It records the files touched, the last open task or
#     blocker, and the last completed handoff if one exists. A summary that
#     guesses at meaning would be worse than none
# (2) Memory promotion via session-synthesize.sh if governance is initialized
#
# Read stdin so PreCompact's payload doesn't block; we use only the path
PAYLOAD="$(cat 2>/dev/null || echo '{}')"

PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

# --- (1) Pre-compact handoff, structural extraction only ---
TRANSCRIPT_PATH="$(printf '%s' "$PAYLOAD" | python3 -c "
import json, sys
try: print(json.load(sys.stdin).get('transcript_path', ''))
except Exception: print('')
" 2>/dev/null)"

if [ -n "$TRANSCRIPT_PATH" ] && [ -f "$TRANSCRIPT_PATH" ]; then
    mkdir -p "$PROJECT_DIR/.agent"
    HANDOFF="$PROJECT_DIR/.agent/last-session-handoff.md"
    {
        echo "# Last-session handoff (pre-compact structural extraction)"
        echo ""
        echo "_Generated $(date -u +%Y-%m-%dT%H:%M:%SZ) by pre-compact-synthesize.sh._"
        echo "_STRUCTURAL extraction only - no semantic interpretation. Treat as a coarse pointer to the in-flight state, not a summary._"
        echo ""

        echo "## Files touched (paths mentioned in the last 50 transcript entries)"
        echo ""
        tail -n 50 "$TRANSCRIPT_PATH" 2>/dev/null \
            | grep -oE '"file_path"\s*:\s*"[^"]+"' \
            | sed 's/.*"\(.*\)"/    - \1/' \
            | sort -u | head -20
        echo ""

        echo "## Last open blockers / TODOs (grep tail for matching lines)"
        echo ""
        tail -n 100 "$TRANSCRIPT_PATH" 2>/dev/null \
            | python3 -c "
import sys, json, re
seen = []
for line in sys.stdin:
    try: e = json.loads(line)
    except Exception: continue
    msg = e.get('message') or {}
    content = msg.get('content') or e.get('content')
    if isinstance(content, list):
        for p in content:
            if isinstance(p, dict) and isinstance(p.get('text'), str):
                for m in re.finditer(r'(?i)\b(blocked|waiting on|TODO|FIXME|pending)\b[^.\n]{0,150}', p['text']):
                    s = m.group(0).strip()
                    if s not in seen: seen.append(s)
print('\n'.join(f'    - {s}' for s in seen[-8:]))
" 2>/dev/null
        echo ""

        echo "## Last Continuation Contract or COMPLETED-shaped block (handoff signal)"
        echo ""
        tail -n 200 "$TRANSCRIPT_PATH" 2>/dev/null \
            | python3 -c "
import sys, json, re
last = None
for line in sys.stdin:
    try: e = json.loads(line)
    except Exception: continue
    msg = e.get('message') or {}
    content = msg.get('content') or e.get('content')
    if isinstance(content, list):
        for p in content:
            if isinstance(p, dict) and isinstance(p.get('text'), str):
                t = p['text']
                if 'Continuation Contract' in t or re.search(r'^\*\*What\*\*', t, re.M):
                    last = t
if last:
    for ln in last.splitlines()[:30]:
        print('    ' + ln)
" 2>/dev/null
        echo ""

        # KG-aware retrieval (Wave D #15, 2026-05-17): if graphify exists,
        # list which communities the touched files belong to. Post-compact
        # agent gets the relevant chunk of the graph already pinpointed
        if [ -f "$PROJECT_DIR/graphify-out/GRAPH_REPORT.md" ]; then
            echo "## Knowledge-graph hint (relevant communities for this session)"
            echo ""
            # Grep the graph report for communities whose nodes overlap
            # touched-file basenames. Heuristic: list any community whose
            # name or member-list mentions one of the touched basenames
            TOUCHED_BASENAMES="$(tail -n 50 "$TRANSCRIPT_PATH" 2>/dev/null \
                | grep -oE '"file_path"\s*:\s*"[^"]+"' \
                | sed 's/.*"\(.*\)"/\1/' \
                | xargs -I{} basename {} 2>/dev/null \
                | sed 's/\.[^.]*$//' \
                | sort -u)"
            if [ -n "$TOUCHED_BASENAMES" ]; then
                # Build a regex of basenames; grep communities section for matches
                PATTERN="$(printf '%s\n' "$TOUCHED_BASENAMES" | paste -sd'|' -)"
                awk '/^## Communities/,/^## [^C]/' "$PROJECT_DIR/graphify-out/GRAPH_REPORT.md" 2>/dev/null \
                    | grep -iE "$PATTERN" 2>/dev/null \
                    | head -6 \
                    | sed 's/^/    /' \
                    || echo "    (no community matches for touched files)"
            else
                echo "    (no touched files detected - no community hint)"
            fi
            echo ""
        fi

        echo "_End handoff. Bundle's next SessionStart will include this as Section 10._"
    } > "$HANDOFF"
fi

# --- (2) Memory promotion (existing) ---

if [ ! -f "$PROJECT_DIR/governance/PROMOTION_QUEUE.md" ]; then
    exit 0
fi

if [ ! -x "$PROJECT_DIR/scripts/session/session-synthesize.sh" ]; then
    exit 0
fi

# Run quietly. Detach from the parent's process group via setsid (when
# available) so the synthesizer survives Claude's compaction proceeding
# Time-bound to avoid runaway tasks if Ollama hangs
if command -v setsid >/dev/null 2>&1; then
    setsid -f bash -c "cd \"$PROJECT_DIR\" && timeout 60 ./scripts/session/session-synthesize.sh --quiet --since 7d" >/dev/null 2>&1 || true
elif command -v nohup >/dev/null 2>&1; then
    nohup bash -c "cd \"$PROJECT_DIR\" && timeout 60 ./scripts/session/session-synthesize.sh --quiet --since 7d" >/dev/null 2>&1 &
    disown 2>/dev/null || true
else
    ( cd "$PROJECT_DIR" && timeout 60 ./scripts/session/session-synthesize.sh --quiet --since 7d ) >/dev/null 2>&1 &
fi
exit 0
