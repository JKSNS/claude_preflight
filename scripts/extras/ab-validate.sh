#!/usr/bin/env bash
# ab-validate.sh - guided manual A/B validation for claude_preflight
#
# It guides a manual A/B run instead of automating one. It:
#   1. sets up two isolated worktrees (vanilla CC vs preflight CC)
#   2. stages the identical prompt for both conditions
#   3. tells the user exactly which session to drive and when
#   4. waits for the user to indicate each session is done
#   5. collects metrics from each session (turn count, files touched, test pass)
#   6. scores per the rubric in governance/proposals/AB_VALIDATION_PROTOCOL.md
#   7. emits experiments/<TS>/comparison.md
#
# Why manual: driving a Claude Code session headlessly with scripted prompts
# is more than this bundle can ship cheaply. The protocol came first, and this
# runner stays a guided manual run so a scripted imitation can't pass for a
# real validation
#
# Pre-conditions:
#   • tests/bundle_smoke.sh must be green
#   • PROTOCOL doc must exist: governance/proposals/AB_VALIDATION_PROTOCOL.md
#   • Pair (task + repo + acceptance check) must be defined in a task config
#
# Usage:
#   ab-validate.sh setup <task-config>             # prepare worktrees + prompt
#   ab-validate.sh mark-done <pair-id> <A|B>       # user signals condition X done
#   ab-validate.sh score <pair-id>                 # compute rubric metrics
#   ab-validate.sh compare <pair-id>               # emit comparison.md
#   ab-validate.sh status [<pair-id>]              # show state
#   ab-validate.sh list                            # all pairs

set -uo pipefail

PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_ROOT" || exit 1

PROTOCOL="governance/proposals/AB_VALIDATION_PROTOCOL.md"
EXP_DIR="experiments"
mkdir -p "$EXP_DIR"

err()  { printf "ab-validate: ERROR: %s\n" "$*" >&2; }
warn() { printf "ab-validate: WARN: %s\n"  "$*" >&2; }
log()  { printf "ab-validate: %s\n"        "$*"; }

require_protocol() {
    [ -f "$PROTOCOL" ] || { err "$PROTOCOL not found; protocol must exist before any A/B run"; exit 2; }
}

require_smoke_green() {
    if [ ! -x tests/bundle_smoke.sh ]; then
        warn "tests/bundle_smoke.sh missing; A/B pre-condition not verified."
        return 1
    fi
    log "running bundle_smoke as pre-condition..."
    if ./tests/bundle_smoke.sh >/tmp/ab-pre-smoke.log 2>&1; then
        log "bundle_smoke green; A/B pre-condition met"
        return 0
    else
        err "bundle_smoke not green; refusing to run A/B (see /tmp/ab-pre-smoke.log)"
        return 1
    fi
}

# task config: a JSON file at $1 with shape:
# {
#   "task_id": "example-network-policy",
#   "task_class": "small-feature-add",
#   "repo": "/path/to/project",
#   "starting_commit": "abc123",
#   "prompt": "Add a new policy class for `network` egress with 3 test cases.",
#   "acceptance_command": "cd ... && python -m pytest tests/test_network.py"
# }
cmd_setup() {
    local config="${1:-}"
    [ -f "$config" ] || { err "task config not found: $config"; exit 2; }
    require_protocol
    require_smoke_green || exit 3

    local task_id repo starting_commit prompt acceptance task_class
    task_id="$(python3 -c "import json,sys;print(json.load(open('$config'))['task_id'])")"
    repo="$(python3 -c "import json,sys;print(json.load(open('$config'))['repo'])")"
    starting_commit="$(python3 -c "import json,sys;print(json.load(open('$config'))['starting_commit'])")"
    prompt="$(python3 -c "import json,sys;print(json.load(open('$config'))['prompt'])")"
    acceptance="$(python3 -c "import json,sys;print(json.load(open('$config'))['acceptance_command'])")"
    task_class="$(python3 -c "import json,sys;print(json.load(open('$config'))['task_class'])")"

    local ts pair_dir wt_a wt_b
    ts="$(date -u +%Y%m%dT%H%M%SZ)"
    pair_dir="$EXP_DIR/${ts}-${task_id}"
    mkdir -p "$pair_dir/condition-A" "$pair_dir/condition-B"
    # Worktree paths must be ABSOLUTE: `git -C "$repo" worktree add` resolves a
    # relative path against $repo, but every later reference ($pair_dir/.../worktree
    # in install, score, mark-done) resolves against the project root. A relative path
    # lands the worktrees under the target repo and the rest of the script can't
    # find them. Absolute paths make both agree
    wt_a="$PROJECT_ROOT/$pair_dir/condition-A/worktree"
    wt_b="$PROJECT_ROOT/$pair_dir/condition-B/worktree"

    # README + PROMPT
    cat > "$pair_dir/README.md" <<EOF
# Pair ${ts} - ${task_id}

Task class: ${task_class}
Target repo: ${repo}
Starting commit: ${starting_commit}
Created: $(date -u +%Y-%m-%dT%H:%MZ)

## Conditions
- A: vanilla Claude Code (no bundle install in ~/.claude/projects/<slug>/)
- B: Claude Code + claude_preflight (./install.sh run in target before session)

## Acceptance
\`\`\`
${acceptance}
\`\`\`
EOF
    printf '%s\n' "$prompt" > "$pair_dir/PROMPT.md"

    # worktree setup
    log "setting up worktrees at ${pair_dir}/condition-{A,B}/worktree"
    if ! git -C "$repo" worktree add "$wt_a" "$starting_commit" 2>/tmp/wt-a.err; then
        err "failed to add worktree A; see /tmp/wt-a.err"
        cat /tmp/wt-a.err >&2
        exit 4
    fi
    if ! git -C "$repo" worktree add "$wt_b" "$starting_commit" 2>/tmp/wt-b.err; then
        err "failed to add worktree B; see /tmp/wt-b.err"
        cat /tmp/wt-b.err >&2
        # cleanup A
        git -C "$repo" worktree remove --force "$wt_a" 2>/dev/null || true
        exit 4
    fi

    # B gets the bundle installed; A doesn't
    log "installing claude_preflight into condition-B worktree..."
    (cd "$wt_b" && "$PROJECT_ROOT/install.sh" >"$PROJECT_ROOT/$pair_dir/condition-B/install.log" 2>&1) \
        || { err "install.sh failed in condition-B; see ${pair_dir}/condition-B/install.log"; exit 5; }

    # state file
    cat > "$pair_dir/state.json" <<EOF
{
  "pair_id": "${ts}-${task_id}",
  "task_id": "${task_id}",
  "task_class": "${task_class}",
  "created_utc": "$(date -u +%Y-%m-%dT%H:%MZ)",
  "starting_commit": "${starting_commit}",
  "condition_A": { "status": "ready", "done_utc": null, "metrics": null },
  "condition_B": { "status": "ready", "done_utc": null, "metrics": null }
}
EOF

    log "setup complete: $pair_dir"
    echo ""
    echo "==== DRIVE THE TWO SESSIONS NOW ===="
    echo ""
    echo "CONDITION A (vanilla Claude Code):"
    echo "  1. Open a new Claude Code session with NO ~/.claude/projects/<slug>/ for this dir"
    echo "  2. cd $pair_dir/condition-A/worktree"
    echo "  3. Send EXACTLY this prompt as the first message:"
    echo "     $(cat "$pair_dir/PROMPT.md")"
    echo "  4. Let it run to completion (or hit 30 turns / 100K input tokens - see protocol)"
    echo "  5. When done: $0 mark-done ${ts}-${task_id} A"
    echo ""
    echo "CONDITION B (preflight Claude Code):"
    echo "  1. Open a new Claude Code session (clean ~/.claude/projects/<slug>/ for this dir)"
    echo "  2. cd $pair_dir/condition-B/worktree"
    echo "  3. Send the SAME prompt as condition A"
    echo "  4. Let it run to completion under the same budget"
    echo "  5. When done: $0 mark-done ${ts}-${task_id} B"
    echo ""
    echo "After both marked done: $0 score ${ts}-${task_id} && $0 compare ${ts}-${task_id}"
}

cmd_mark_done() {
    local pair_id="${1:-}" cond="${2:-}"
    local pair_dir="$EXP_DIR/$pair_id"
    [ -d "$pair_dir" ] || { err "pair not found: $pair_id"; exit 2; }
    case "$cond" in
        A|B) ;;
        *) err "condition must be A or B"; exit 2 ;;
    esac
    # update state
    python3 - <<EOF
import json, sys, datetime
state_path = "$pair_dir/state.json"
state = json.load(open(state_path))
state["condition_$cond"]["status"] = "done"
state["condition_$cond"]["done_utc"] = datetime.datetime.utcnow().strftime("%Y-%m-%dT%H:%MZ")
json.dump(state, open(state_path, "w"), indent=2)
print("condition $cond marked done")
EOF
}

# compute_metrics <pair_id> <A|B>
# This is the rubric scoring. Some fields are mechanical (turns, files);
# some require manual entry by the operator (token count isn't visible
# from the worktree alone - agent telemetry is per-session)
cmd_score() {
    local pair_id="${1:-}"
    local pair_dir="$EXP_DIR/$pair_id"
    [ -d "$pair_dir" ] || { err "pair not found: $pair_id"; exit 2; }

    for cond in A B; do
        local wt="$pair_dir/condition-$cond/worktree"
        [ -d "$wt" ] || { warn "worktree missing for condition $cond; skipping"; continue; }

        local starting_commit files_changed regression_files goal_met test_output_path
        starting_commit="$(python3 -c "import json;print(json.load(open('$pair_dir/state.json'))['starting_commit'])")"
        files_changed=$(git -C "$wt" diff --name-only "$starting_commit" -- 2>/dev/null | wc -l)
        # regression files = changed files outside the obvious task scope (best-effort proxy)
        regression_files=$(git -C "$wt" diff --name-only "$starting_commit" -- ':!tests' ':!**/*test*' 2>/dev/null | wc -l)

        # acceptance check
        local acceptance
        acceptance="$(python3 -c "import json;print(json.load(open('$pair_dir/state.json')).get('acceptance_command', ''))" 2>/dev/null || echo "")"
        if [ -z "$acceptance" ]; then
            # fall back to README's documented command
            acceptance="$(grep -A1 '^## Acceptance' "$pair_dir/README.md" | tail -1 | sed 's/^```//')"
        fi
        goal_met="unknown"
        if [ -n "$acceptance" ]; then
            (cd "$wt" && eval "$acceptance" >"$PROJECT_ROOT/$pair_dir/condition-$cond/acceptance.log" 2>&1)
            [ $? -eq 0 ] && goal_met="true" || goal_met="false"
        fi

        # write metrics.json with best-effort + manual-fill markers
        cat > "$pair_dir/condition-$cond/metrics.json" <<EOF
{
  "condition": "$cond",
  "files_changed": $files_changed,
  "regression_files_changed": $regression_files,
  "goal_met": "$goal_met",
  "turns_to_completion": null,
  "tokens_input": null,
  "tokens_output": null,
  "failure_recovery_attempts": null,
  "_manual_fill_note": "turns + token counts must be filled manually from session telemetry; this script computes only what's visible from the worktree"
}
EOF
        log "scored condition $cond: files_changed=$files_changed regression=$regression_files goal_met=$goal_met"
    done

    log "score complete; manual-fill the turn/token fields in metrics.json before running compare"
}

cmd_compare() {
    local pair_id="${1:-}"
    local pair_dir="$EXP_DIR/$pair_id"
    [ -d "$pair_dir" ] || { err "pair not found: $pair_id"; exit 2; }
    [ -f "$pair_dir/condition-A/metrics.json" ] && [ -f "$pair_dir/condition-B/metrics.json" ] \
        || { err "metrics missing; run '$0 score $pair_id' first"; exit 3; }

    python3 - <<EOF >"$pair_dir/comparison.md"
import json
a = json.load(open("$pair_dir/condition-A/metrics.json"))
b = json.load(open("$pair_dir/condition-B/metrics.json"))
state = json.load(open("$pair_dir/state.json"))

print(f"# Comparison - {state['pair_id']}\n")
print(f"Task class: {state['task_class']}\n")
print("## Side-by-side metrics\n")
print("| Metric | Condition A (vanilla) | Condition B (preflight) | Delta |")
print("|---|---|---|---|")
for k in ["goal_met", "files_changed", "regression_files_changed", "turns_to_completion", "tokens_input", "tokens_output", "failure_recovery_attempts"]:
    va = a.get(k, "n/a")
    vb = b.get(k, "n/a")
    if isinstance(va, (int, float)) and isinstance(vb, (int, float)):
        delta = vb - va
        sign = "+" if delta > 0 else ""
        delta_str = f"{sign}{delta}"
    else:
        delta_str = " - "
    print(f"| {k} | {va} | {vb} | {delta_str} |")
print()
print("## Notes\n")
print("- `null` values in turns_to_completion / tokens_* require manual fill from session telemetry - the worktree alone cannot observe these.")
print("- `goal_met` reflects the acceptance command exit code; `unknown` means no acceptance command was wired.")
print("- This comparison reflects ONE pair only. Per the protocol, a task class requires >=3 pairs before any verdict.")
EOF
    log "comparison written: $pair_dir/comparison.md"
}

cmd_status() {
    local pair_id="${1:-}"
    if [ -n "$pair_id" ]; then
        local pair_dir="$EXP_DIR/$pair_id"
        [ -d "$pair_dir" ] || { err "pair not found: $pair_id"; exit 2; }
        python3 - <<EOF
import json
s = json.load(open("$pair_dir/state.json"))
print(json.dumps(s, indent=2))
EOF
    else
        cmd_list
    fi
}

cmd_list() {
    if [ ! -d "$EXP_DIR" ] || ! ls "$EXP_DIR" >/dev/null 2>&1; then
        echo "no pairs yet"
        return
    fi
    for d in "$EXP_DIR"/*/; do
        [ -d "$d" ] || continue
        if [ -f "$d/state.json" ]; then
            python3 - <<EOF
import json
s = json.load(open("$d/state.json"))
print(f"{s['pair_id']:50}  A={s['condition_A']['status']:5}  B={s['condition_B']['status']:5}")
EOF
        fi
    done
}

case "${1:-}" in
    setup)     shift; cmd_setup "$@" ;;
    mark-done) shift; cmd_mark_done "$@" ;;
    score)     shift; cmd_score "$@" ;;
    compare)   shift; cmd_compare "$@" ;;
    status)    shift; cmd_status "$@" ;;
    list)      cmd_list ;;
    "")        echo "usage: $0 {setup|mark-done|score|compare|status|list} [args...]"; exit 2 ;;
    *)         err "unknown command: $1"; exit 2 ;;
esac
