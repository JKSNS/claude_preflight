#!/usr/bin/env bash
# council.sh - LLM Council for high-stakes decisions and project brainstorming
#
# Tiered, three-stage council. The AGENT picks the tier by stakes - the user is
# NOT asked which decision gets which tier:
#   - lean (DEFAULT): 3 lenses (skeptic/architect/engineer) + 2 reviewers +
#     self-chair (~5-6 calls). Routine-but-real decisions
#   - full (--tier full): 5 lenses + 5 reviewers + chairman (~11 calls). ONLY for
#     irreversible / high-stakes / strict-class decisions
#   - single (--tier single): 1 disk-grounded adversarial pass, no peer review
#     Low-stakes sanity check
#   - custom (--lenses "a b c"): per-project roster for niche lenses. Each needs a
#     <lens>.md in the playbook dir; the project-local dir wins (playbook_dir), so
#     a project drops regime.md / quant.md / threat-model.md there. The generic 5
#     (skeptic/architect/maximalist/fresh-eyes/engineer) are the default outline
#
# Stages: (1) lenses respond in parallel; (2) reviewers see the responses
# anonymized A.. and answer strongest / blind-spot / what-all-missed; (3) the
# running agent self-chairs the synthesis (Agrees / Clashes / Blind-spots /
# Recommendation / One-thing-first / LOG-TO), having seen every response
#
# Every voice checks each claim against the repo and cites path:line. It's the
# cheapest way to better answers and needs no extra agents
#
# For real decisions and brainstorming, not every dev iteration. Use
# scripts/governance/adversarial-audit.sh for iterative code review
#
# Two run modes:
#
#   --via agent    (DEFAULT)
#                  Script stages all 11 prompts to disk and exits with
#                  per-stage instructions. The running agent dispatches each
#                  prompt via its own Agent / subagent mechanism (Claude,
#                  Codex, whatever the agent IS). The agent writes responses
#                  back to the staged paths, then re-invokes the script
#                  for the next stage. It's the default because it uses the
#                  model the user already pays for and gets real subagent
#                  isolation for anonymization
#
#   --via ollama:<model>
#                  Headless mode. Script makes all 11 calls itself via
#                  curl + Ollama. For cron, CI, scripted use. Single-model
#                  council, and the chairman synthesis flags that as a
#                  limitation
#
#   --via codex
#                  Headless mode using Codex CLI for each call
#
# Usage:
#   ./scripts/governance/council.sh decide "<question>" [--via <mode>] [--leaning "<X>"] [--context <file>]
#   ./scripts/governance/council.sh continue <stage> <session-dir>     # agent-mode handoff
set -uo pipefail

PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_DIR"

CMD="${1:-}"; shift || true

CYAN='\033[0;36m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
log()  { echo -e "${CYAN}[council]${NC} $*"; }
ok()   { echo -e "  ${GREEN}[OK]${NC} $*"; }
warn() { echo -e "  ${YELLOW}[WARN]${NC} $*"; }
err()  { echo -e "  ${RED}[ERR]${NC} $*"; }

playbook_dir() {
    for c in audits/playbooks/council \
             governance/templates/audits/playbooks/council \
             "${PREFLIGHT_HOME:-/tmp/claude_preflight}/governance/templates/audits/playbooks/council"; do
        [ -d "$c" ] && { echo "$c"; return 0; }
    done
    return 1
}

cmd_decide() {
    local question=""
    local context_file=""
    local user_leaning=""
    local via="agent"
    # Tier is lean (3 lenses, 2 reviewers, self-chair), full (5/5), or single (one
    # disk-grounded adversarial pass, no peer review). The agent picks it by stakes;
    # the user isn't asked
    local tier="lean"
    # --lenses "a b c" sets a custom per-project roster; each lens needs a <lens>.md
    # in the playbook dir
    local lenses_override=""
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --context)   shift; context_file="${1:-}" ;;
            --context=*) context_file="${1#--context=}" ;;
            --leaning)   shift; user_leaning="${1:-}" ;;
            --leaning=*) user_leaning="${1#--leaning=}" ;;
            --via)       shift; via="${1:-agent}" ;;
            --via=*)     via="${1#--via=}" ;;
            --tier)      shift; tier="${1:-lean}" ;;
            --tier=*)    tier="${1#--tier=}" ;;
            --lenses)    shift; lenses_override="${1:-}" ;;
            --lenses=*)  lenses_override="${1#--lenses=}" ;;
            *) [ -z "$question" ] && question="$1" ;;
        esac
        shift
    done

    if [ "$question" = "-" ]; then
        question="$(cat)"
    fi

    if [ -z "$question" ]; then
        echo "council: 'decide' requires a question" >&2
        exit 2
    fi

    # Refuse validation seeking - the council is theater on a decided question
    # This is the floor; the agent (caller) must enforce the contextual cases
    # (where the user telegraphed their preferred answer in prior turns)
    if echo "$question" | grep -qiE "^(am i right|validate|confirm) (that |my |this )" ; then
        cat <<EOF
[council] this looks like validation-seeking, not decision support.
          The council finds blind spots and tradeoffs; you've framed
          a question that asks for agreement instead. Reframe as a
          neutral question (e.g. "should I do X or Y, given Z context")
          and re-run.
EOF
        exit 1
    fi

    local pb_dir; pb_dir="$(playbook_dir)"
    if [ -z "$pb_dir" ]; then
        err "no council playbook directory found"
        exit 2
    fi

    local ts; ts="$(date -u +%Y%m%dT%H%M%SZ)"
    local out_dir="governance/councils/${ts}"
    mkdir -p "$out_dir/prompts"

    # Build the project context that every lens sees
    local context_payload=""
    if [ -f .agent/project-ingest.md ]; then
        context_payload="$(printf '%s' '## Project context (from .agent/project-ingest.md, head)')
$(head -200 .agent/project-ingest.md)
"
    elif [ -f CLAUDE.md ]; then
        context_payload="$(printf '%s' '## Project context (CLAUDE.md head)')
$(head -150 CLAUDE.md)
"
    fi
    if [ -n "$context_file" ] && [ -f "$context_file" ]; then
        context_payload="${context_payload}

## Additional context (from $context_file)
$(head -200 "$context_file")
"
    fi

    # Per-lens directive: only the Skeptic gets the explicit anti-position
    # when --leaning is set. The other four stay balanced
    skeptic_directive=""
    other_lens_directive=""
    if [ -n "$user_leaning" ]; then
        skeptic_directive="

## User's stated leaning

The user is currently leaning toward: ${user_leaning}

Your job is to assume this leaning is wrong. Find every reason it fails.
"
        other_lens_directive="

## Context: user's stated leaning

The user is currently leaning toward: ${user_leaning}

Assess on the merits. The Skeptic is taking the explicit anti-position; you do not need to oppose for opposition's sake. Stay balanced.
"
    fi

    # Save the question + context
    {
        echo "# Council question - $ts"
        echo ""
        echo "Run mode: --via $via"
        if [ -n "$user_leaning" ]; then
            echo "User's stated leaning: $user_leaning"
        fi
        echo ""
        echo "## Question"
        echo ""
        echo "$question"
        echo ""
        if [ -n "$context_payload" ]; then
            echo "$context_payload"
        fi
    } > "$out_dir/question.md"

    # Every voice, lenses and reviewers alike, gets the grounding requirement:
    # voices that check the repo find real defects, and voices that theorize
    # produce filler. It doesn't depend on lens count, so it needs no extra agents
    local GROUNDING="
## Grounding requirement (mandatory)

Verify every load-bearing claim against the actual repo BEFORE asserting it - open
the file, cite \`path:line\`. An unchecked assertion is filler and will be
discounted. If a claim can't be verified, say so explicitly instead of asserting it.
"

    # Lens roster. Priority: explicit --lenses (custom per-project - the niche
    # lenses a domain needs) > tier default (the generic outline). Each lens needs
    # a <lens>.md template; the project-local playbook dir wins (playbook_dir()),
    # so a project drops its own (regime.md, quant.md, threat-model.md, ...) there
    local lenses
    if [ -n "$lenses_override" ]; then
        lenses="$lenses_override"; tier="custom"
    else
        case "$tier" in
            full)   lenses="skeptic architect maximalist fresh-eyes engineer" ;;
            single) lenses="skeptic" ;;
            *)      tier="lean"; lenses="skeptic architect engineer" ;;
        esac
    fi
    local _kept="" _l
    for _l in $lenses; do
        if [ -f "$pb_dir/${_l}.md" ]; then _kept="$_kept $_l"
        else warn "no playbook for lens '$_l' - drop $pb_dir/${_l}.md to use it; skipped"; fi
    done
    lenses="$(echo $_kept | xargs)"
    [ -z "$lenses" ] && { err "no valid lenses (need <lens>.md templates in $pb_dir)"; exit 2; }

    # Stage 1 prompt files - one per lens
    log "stage 1 prompts [$tier tier, $(echo $lenses | wc -w) lens(es)] → $out_dir/prompts/"
    for lens in $lenses; do
        local pb="$pb_dir/${lens}.md"
        if [ ! -f "$pb" ]; then
            warn "no playbook for $lens - skipped"
            continue
        fi
        local lens_specific=""
        if [ "$lens" = "skeptic" ]; then
            lens_specific="$skeptic_directive"
        else
            lens_specific="$other_lens_directive"
        fi
        {
            cat "$pb"
            echo "$GROUNDING"
            echo ""
            if [ -n "$lens_specific" ]; then echo "$lens_specific"; fi
            echo "---"
            echo ""
            echo "## Question for the council"
            echo ""
            echo "$question"
            echo ""
            if [ -n "$context_payload" ]; then echo "$context_payload"; fi
        } > "$out_dir/prompts/stage1-${lens}.md"
    done
    ok "stage 1 prompts written"

    # Save meta.json with the tier and the lens set that ran, so stages 2 and 3
    # read it instead of assuming five lenses
    local LENS_JSON; LENS_JSON="$(echo "$lenses" | tr ' ' '\n' | sed 's/.*/"&"/' | paste -sd, -)"
    cat > "$out_dir/meta.json" <<META
{
  "timestamp": "${ts}",
  "question_first_line": "$(echo "$question" | head -1 | head -c 100 | python3 -c 'import sys,json; print(json.dumps(sys.stdin.read())[1:-1])')",
  "via": "${via}",
  "user_leaning": "$(echo "$user_leaning" | python3 -c 'import sys,json; print(json.dumps(sys.stdin.read().strip())[1:-1])')",
  "stages": ["lens-responses", "peer-review", "chairman-synthesis"],
  "tier": "${tier}",
  "lenses": [${LENS_JSON}],
  "current_stage": 1
}
META

    case "$via" in
        agent)
            local nlens; nlens="$(echo $lenses | wc -w)"
            if [ "$tier" = "single" ]; then
                cat <<EOF

[council] stage 1 staged - SINGLE tier (1 disk-grounded adversarial pass, no peer review).

  AGENT, DO THIS:

  Spawn 1 subagent with this prompt; collect its response:
    prompt:   $out_dir/prompts/stage1-skeptic.md
    response: $out_dir/stage1-skeptic.md

  Then SELF-CHAIR: read it, verify its claims against disk, decide. Do NOT run
  continue - single tier has no peer-review stage.
EOF
            else
                cat <<EOF

[council] stage 1 staged - $tier tier ($nlens lenses). The agent dispatches now.

  AGENT, DO THIS:

  Spawn $nlens subagents in parallel (Agent tool, one per lens). Each gets the
  prompt from one file; collect the response into the matching output:

$(for lens in $lenses; do
    echo "    prompt:   $out_dir/prompts/stage1-${lens}.md"
    echo "    response: $out_dir/stage1-${lens}.md"
done)

  Each response: 150-300 words, verbatim (no preamble), grounded in disk
  (cite path:line). When all $nlens are written, run:
      $0 continue 2 $out_dir
EOF
            fi
            ;;
        ollama:*)
            local model="${via#ollama:}"
            run_ollama_stage1 "$out_dir" "$model" "$lenses"
            log "stage 1 done; advancing to stage 2"
            cmd_continue 2 "$out_dir" --via "$via"
            ;;
        codex)
            err "--via codex not yet implemented in headless mode"
            exit 2
            ;;
        *)
            err "unknown --via mode: $via"
            exit 2
            ;;
    esac
}

# Headless ollama dispatcher (single-model council)
run_ollama_stage1() {
    local out_dir="$1" model="$2" lenses="$3"
    local OLLAMA_HOST="${OLLAMA_HOST:-http://host.docker.internal:11434}"
    if ! curl -sf -o /dev/null "${OLLAMA_HOST}/api/tags" 2>/dev/null; then
        err "ollama unreachable at $OLLAMA_HOST"
        exit 3
    fi
    log "stage 1 via ollama:$model - 5 lenses in parallel"
    local pids=()
    for lens in $lenses; do
        (
            local prompt; prompt="$(cat "$out_dir/prompts/stage1-${lens}.md")"
            local body; body="$(python3 -c "
import json, sys
print(json.dumps({'model': '$model', 'prompt': sys.stdin.read(), 'stream': False, 'keep_alive': 0, 'options': {'temperature': 0.7, 'num_predict': 800}}))
" <<< "$prompt")"
            local response
            response="$(curl -sf -X POST "${OLLAMA_HOST}/api/generate" -d "$body" 2>/dev/null \
                | python3 -c "import json,sys; print(json.load(sys.stdin).get('response', '(no response)'))" 2>/dev/null \
                || echo "(ollama call failed for $lens)")"
                ( bash "$(git rev-parse --show-toplevel 2>/dev/null || pwd)/scripts/graph/ollama-restart.sh" >/dev/null 2>&1 & ) 2>/dev/null
            echo "$response" > "$out_dir/stage1-${lens}.md"
        ) &
        pids+=($!)
    done
    for pid in "${pids[@]}"; do wait "$pid"; done
    ok "stage 1 done"
}

cmd_continue() {
    local stage="${1:-}" out_dir="${2:-}"
    shift 2 || true
    local via="agent"
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --via) shift; via="${1:-agent}" ;;
            --via=*) via="${1#--via=}" ;;
        esac
        shift
    done
    [ -z "$stage" ] || [ -z "$out_dir" ] && { echo "usage: $0 continue <2|3> <session-dir>" >&2; exit 2; }
    [ -d "$out_dir" ] || { err "no such session: $out_dir"; exit 2; }

    case "$stage" in
        2) cmd_stage2 "$out_dir" "$via" ;;
        3) cmd_stage3 "$out_dir" "$via" ;;
        *) err "stage must be 2 or 3"; exit 2 ;;
    esac
}

cmd_stage2() {
    local out_dir="$1" via="$2"
    local pb_dir; pb_dir="$(playbook_dir)"

    # Read the ACTUAL lens set + tier from meta.json (lean=3, full=5, single=1)
    local lenses tier nreviewers
    lenses="$(python3 -c "import json;print(' '.join(json.load(open('$out_dir/meta.json'))['lenses']))" 2>/dev/null)"
    [ -z "$lenses" ] && lenses="skeptic architect maximalist fresh-eyes engineer"
    tier="$(python3 -c "import json;print(json.load(open('$out_dir/meta.json')).get('tier','full'))" 2>/dev/null)"
    case "$tier" in
        full)   nreviewers=5 ;;
        single) err "single tier has no peer-review stage - self-chair from the stage-1 response"; exit 2 ;;
        *)      nreviewers=2 ;;
    esac
    # Verify each lens's stage-1 response exists
    for lens in $lenses; do
        if [ ! -f "$out_dir/stage1-${lens}.md" ]; then
            err "missing stage 1 response: stage1-${lens}.md"
            exit 2
        fi
    done

    # Anonymize: shuffle the N lenses onto letters A.. (randomized)
    python3 - "$out_dir" "$lenses" <<'PY' > "$out_dir/.anon-map.json"
import json, random, sys, string
out_dir, lenses = sys.argv[1], sys.argv[2].split()
shuffled = lenses[:]; random.shuffle(shuffled)
labels = list(string.ascii_uppercase[:len(shuffled)])
print(json.dumps({"label_to_lens": dict(zip(labels, shuffled))}))
PY

    # Build the peer-review prompt with the N anonymized responses
    local peer_pb="$pb_dir/peer-review.md"
    local question
    question="$(awk '
        $0 ~ "^## Question$" { in_q=1; next }
        $0 ~ "^## " && in_q { exit }
        in_q              { print }
    ' "$out_dir/question.md" | sed '/./,$!d' | sed -e :a -e '/^$/{$d;N;ba' -e '}')"

    local letters; letters="$(python3 -c "import json;print(' '.join(sorted(json.load(open('$out_dir/.anon-map.json'))['label_to_lens'])))")"
    local responses_block="" letter lens
    for letter in $letters; do
        lens="$(python3 -c "import json;print(json.load(open('$out_dir/.anon-map.json'))['label_to_lens']['$letter'])")"
        responses_block+="**Response ${letter}:**
$(cat "$out_dir/stage1-${lens}.md")

"
    done
    local letter_list nlens
    letter_list="$(echo $letters | sed 's/ /, /g')"
    nlens="$(echo $letters | wc -w)"

    local peer_prompt; peer_prompt="$(cat "$peer_pb")"
    peer_prompt="${peer_prompt//\{\{QUESTION\}\}/$question}"
    peer_prompt="${peer_prompt//\{\{RESPONSES\}\}/$responses_block}"
    peer_prompt="${peer_prompt//\{\{LETTERS\}\}/$letter_list}"
    peer_prompt="${peer_prompt//\{\{N\}\}/$nlens}"

    # Save the prompt for each reviewer (count set by tier)
    local r
    for r in $(seq 1 "$nreviewers"); do
        echo "$peer_prompt" > "$out_dir/prompts/stage2-reviewer-${r}.md"
    done

    case "$via" in
        agent)
            cat <<EOF

[council] stage 2 staged. The agent dispatches now.

  AGENT, DO THIS:

  Spawn $nreviewers reviewer subagents in parallel. Each gets the same anonymized
  peer-review prompt and MUST verify claims against disk (cite path:line). Save
  each reviewer's response to the matching file:

$(for r in $(seq 1 "$nreviewers"); do
    echo "    prompt:   $out_dir/prompts/stage2-reviewer-${r}.md"
    echo "    response: $out_dir/stage2-reviewer-${r}.md"
done)

  When all $nreviewers are written, run:
      $0 continue 3 $out_dir
EOF
            ;;
        ollama:*)
            local model="${via#ollama:}"
            local OLLAMA_HOST="${OLLAMA_HOST:-http://host.docker.internal:11434}"
            log "stage 2 via ollama:$model - 5 reviewers in parallel"
            local rpids=()
            for r in 1 2 3 4 5; do
                (
                    local body; body="$(python3 -c "
import json, sys
print(json.dumps({'model': '$model', 'prompt': sys.stdin.read(), 'stream': False, 'keep_alive': 0, 'options': {'temperature': 0.5, 'num_predict': 600}}))
" <<< "$peer_prompt")"
                    curl -sf -X POST "${OLLAMA_HOST}/api/generate" -d "$body" 2>/dev/null \
                        | python3 -c "import json,sys; print(json.load(sys.stdin).get('response', '(no response)'))" 2>/dev/null \
                        > "$out_dir/stage2-reviewer-${r}.md" \
                        || echo "(ollama call failed)" > "$out_dir/stage2-reviewer-${r}.md"
                        ( bash "$(git rev-parse --show-toplevel 2>/dev/null || pwd)/scripts/graph/ollama-restart.sh" >/dev/null 2>&1 & ) 2>/dev/null
                ) &
                rpids+=($!)
            done
            for pid in "${rpids[@]}"; do wait "$pid"; done
            cmd_continue 3 "$out_dir" --via "$via"
            ;;
    esac
}

cmd_stage3() {
    local out_dir="$1" via="$2"
    local pb_dir; pb_dir="$(playbook_dir)"

    # Read the actual lens set + reviewer count from meta.json
    local lenses tier nreviewers
    lenses="$(python3 -c "import json;print(' '.join(json.load(open('$out_dir/meta.json'))['lenses']))" 2>/dev/null)"
    [ -z "$lenses" ] && lenses="skeptic architect maximalist fresh-eyes engineer"
    tier="$(python3 -c "import json;print(json.load(open('$out_dir/meta.json')).get('tier','full'))" 2>/dev/null)"
    case "$tier" in full) nreviewers=5 ;; *) nreviewers=2 ;; esac

    # Verify stage-2 reviews exist
    for r in $(seq 1 "$nreviewers"); do
        if [ ! -f "$out_dir/stage2-reviewer-${r}.md" ]; then
            err "missing stage 2 reviewer: stage2-reviewer-${r}.md"
            exit 2
        fi
    done

    # Build consolidated peer-review file with the de-anonymization mapping
    {
        echo "# Stage 2 - anonymized peer review"
        echo ""
        echo "De-anonymized mapping:"
        python3 -c "
import json
m = json.load(open('$out_dir/.anon-map.json'))['label_to_lens']
for k, v in sorted(m.items()):
    print(f'  - {k}: {v}')
"
        echo ""
        for r in $(seq 1 "$nreviewers"); do
            echo "## Reviewer $r"; echo ""
            cat "$out_dir/stage2-reviewer-${r}.md"; echo ""
        done
    } > "$out_dir/stage2-peer-review.md"

    local question
    question="$(awk '
        $0 ~ "^## Question$" { in_q=1; next }
        $0 ~ "^## " && in_q { exit }
        in_q              { print }
    ' "$out_dir/question.md" | sed '/./,$!d' | sed -e :a -e '/^$/{$d;N;ba' -e '}')"

    local chair_pb="$pb_dir/chairman.md"
    local chair_template; chair_template="$(cat "$chair_pb")"
    # Embed only the lenses that ran (lean=3, full=5)
    local lens_block="" peer_text lens
    for lens in $lenses; do
        lens_block+="$(printf '%s' '### ')${lens}
$(cat "$out_dir/stage1-${lens}.md")

"
    done
    peer_text="$(cat "$out_dir/stage2-peer-review.md")"

    local chair_prompt="$chair_template"
    chair_prompt="${chair_prompt//\{\{QUESTION\}\}/$question}"
    chair_prompt="${chair_prompt//\{\{RESPONSES\}\}/$lens_block}"
    chair_prompt="${chair_prompt//\{\{PEER_REVIEWS\}\}/$peer_text}"

    echo "$chair_prompt" > "$out_dir/prompts/stage3-chairman.md"

    case "$via" in
        agent)
            cat <<EOF

[council] stage 3 staged. SELF-CHAIR (default) - do not spawn a 12th agent.

  AGENT, DO THIS:

  You have already seen every lens + peer review in-context. Synthesize the
  verdict YOURSELF, using this prompt as the format guide (Where-Agrees /
  Where-Clashes / Blind-Spots / Recommendation / One-Thing-First / LOG-TO).
  Verify any load-bearing claim against disk before adopting it.
      format guide: $out_dir/prompts/stage3-chairman.md

  Write your verbatim synthesis to:
      response: $out_dir/stage3-synthesis.md

  (Only if tier=full AND you want an independent synthesizer: spawn one subagent
  with the chairman prompt instead of self-chairing.)

  Then read the LOG TO line at the bottom of the synthesis. If it says
  'idea_log', auto-log the verdict via:
      ./scripts/extras/idea-log.sh capture "Council verdict: <question>" \\
          --title "council: <short>" --synthesis "<recommendation>"

  Otherwise, surface the synthesis to the user with:
    - the recommendation
    - the one thing to do first
    - the LOG TO routing decision
EOF
            ;;
        ollama:*)
            local model="${via#ollama:}"
            local OLLAMA_HOST="${OLLAMA_HOST:-http://host.docker.internal:11434}"
            log "stage 3 chairman via ollama:$model"
            local body; body="$(python3 -c "
import json, sys
print(json.dumps({'model': '$model', 'prompt': sys.stdin.read(), 'stream': False, 'keep_alive': 0, 'options': {'temperature': 0.4, 'num_predict': 1200}}))
" <<< "$chair_prompt")"
            curl -sf -X POST "${OLLAMA_HOST}/api/generate" -d "$body" 2>/dev/null \
                | python3 -c "import json,sys; print(json.load(sys.stdin).get('response', '(no response)'))" 2>/dev/null \
                > "$out_dir/stage3-synthesis.md" \
                || echo "(chairman ollama call failed)" > "$out_dir/stage3-synthesis.md"
                ( bash "$(git rev-parse --show-toplevel 2>/dev/null || pwd)/scripts/graph/ollama-restart.sh" >/dev/null 2>&1 & ) 2>/dev/null

            local log_to
            log_to="$(grep -m1 -oE '^LOG TO: \w+' "$out_dir/stage3-synthesis.md" | awk '{print $3}' || echo "")"
            if [ "$log_to" = "idea_log" ] && [ -x scripts/extras/idea-log.sh ]; then
                ./scripts/extras/idea-log.sh capture "Council verdict: $(echo "$question" | head -c 200)" \
                    --title "council verdict" \
                    --context "$out_dir/stage3-synthesis.md" \
                    --synthesis "$(grep -A1 -m1 '## The recommendation' "$out_dir/stage3-synthesis.md" | tail -1 | head -c 300)" \
                    >/dev/null 2>&1 || true
                ok "verdict logged to governance/idea_log.md"
            fi
            ok "council complete - synthesis at $out_dir/stage3-synthesis.md"
            ;;
    esac
}

case "$CMD" in
    decide)   cmd_decide   "$@" ;;
    continue) cmd_continue "$@" ;;
    *)
        cat <<EOF
Usage: $0 decide "<question>" [--via agent|ollama:<model>|codex] [--leaning "<X>"] [--context <file>]
       $0 continue <2|3> <session-dir>

--via agent    (DEFAULT) Stage prompts to disk; running agent dispatches via
               its own subagent mechanism (Claude / whatever you're using).
--via ollama:<model>
               Headless. Script makes all 11 calls itself. Single-model.
--via codex    Headless via Codex CLI (not yet implemented).

Reserved for final outputs and project brainstorming. For iterative dev
audits use scripts/governance/adversarial-audit.sh instead.
EOF
        exit 2
        ;;
esac
