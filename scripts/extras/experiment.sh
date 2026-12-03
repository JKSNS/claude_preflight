#!/usr/bin/env bash
# experiment.sh - run a change as a measured experiment on its own branch
#
# Each experiment runs in its own git branch. Baseline metric captured before
# the change; experiment metric captured after; keep-or-discard decided by
# the delta. Empirical throughput - no more "I think this is faster" claims
#
# Use it on changes worth measuring: "is it better" becomes a number
# instead of a debate
#
# Usage:
#   experiment.sh start <name> <metric-command>     # branch + capture baseline
#   experiment.sh measure <name> <metric-command>   # capture experiment metric
#   experiment.sh compare <name>                    # show baseline vs experiment
#   experiment.sh keep <name>                       # merge experiment branch to main
#   experiment.sh discard <name>                    # delete experiment branch
#   experiment.sh list                              # show active experiments
#
# <metric-command>: a shell command that prints a single number to stdout
# Or one of these canned metric names:
#   self-test    → ./scripts/measure/self-test.sh 2>&1 | awk '/PASS=/{gsub("PASS=",""); print $1}'
#   bundle-size  → ./scripts/session/compile-session-start.sh 2>/dev/null | wc -c
#   amnesia-pass → the pass count from python3 tests/amnesia_regression.py
#   cedar-ms     → ./scripts/measure/preflight-benchmark.sh . 2>/dev/null | awk '/^- Cedar:/{gsub("ms",""); print $3}'
#
# Examples:
#   experiment.sh start hooks-v2 self-test
#   experiment.sh start lighter-bundle bundle-size
#   experiment.sh start regex-cleanup amnesia-pass

set -uo pipefail

PROJECT_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
EXP_DIR="$PROJECT_ROOT/.agent/experiments"
mkdir -p "$EXP_DIR"

err() { echo "[experiment] ERR: $*" >&2; exit 1; }
log() { echo "[experiment] $*"; }

resolve_metric() {
    # Map canned metric names to their commands
    case "$1" in
        self-test)    echo "./scripts/measure/self-test.sh 2>&1 | awk '/PASS=/{gsub(\"PASS=\",\"\"); print \$1}'" ;;
        bundle-size)  echo "./scripts/session/compile-session-start.sh 2>/dev/null | wc -c" ;;
        amnesia-pass) echo "python3 tests/amnesia_regression.py 2>&1 | awk '/AMNESIA REGRESSION:/{split(\$3,a,\"/\"); print a[1]}'" ;;
        cedar-ms)     echo "./scripts/measure/preflight-benchmark.sh . 2>/dev/null | awk '/^- Cedar:/{gsub(\"ms\",\"\"); print \$3}'" ;;
        *)            echo "$1" ;;
    esac
}

cmd_start() {
    local name="${1:-}" metric_cmd_raw="${2:-}"
    [ -n "$name" ] && [ -n "$metric_cmd_raw" ] || err "usage: experiment.sh start <name> <metric-command-or-canned-name>"
    local metric_cmd; metric_cmd="$(resolve_metric "$metric_cmd_raw")"

    local branch="exp/$name"
    if git show-ref --verify --quiet "refs/heads/$branch"; then
        err "branch $branch already exists. Use experiment.sh discard $name first."
    fi

    local baseline_branch; baseline_branch="$(git rev-parse --abbrev-ref HEAD)"
    local baseline_sha;    baseline_sha="$(git rev-parse HEAD)"

    log "capturing baseline metric on $baseline_branch ($baseline_sha)..."
    local baseline_val; baseline_val="$(eval "$metric_cmd" 2>/dev/null | tail -1)"
    [ -n "$baseline_val" ] || err "metric command returned empty: $metric_cmd"
    log "baseline metric: $baseline_val"

    log "creating branch $branch..."
    git checkout -b "$branch" >/dev/null 2>&1 || err "branch checkout failed"

    cat > "$EXP_DIR/$name.json" <<EOF
{
  "name": "$name",
  "branch": "$branch",
  "baseline_branch": "$baseline_branch",
  "baseline_sha": "$baseline_sha",
  "metric_cmd": $(printf '%s' "$metric_cmd" | python3 -c 'import sys,json; print(json.dumps(sys.stdin.read()))'),
  "baseline_value": $(printf '%s' "$baseline_val" | python3 -c 'import sys,json; print(json.dumps(sys.stdin.read().strip()))'),
  "experiment_value": null,
  "started": "$(date -u +%Y-%m-%dT%H:%MZ)",
  "status": "started"
}
EOF
    log "experiment $name started. Make your changes, then: experiment.sh measure $name <metric-command>"
}

cmd_measure() {
    local name="${1:-}"
    local metric_cmd="${2:-}"
    [ -n "$name" ] || err "usage: experiment.sh measure <name> [<metric-command>]"
    local manifest="$EXP_DIR/$name.json"
    [ -f "$manifest" ] || err "experiment $name not found at $manifest"

    if [ -z "$metric_cmd" ]; then
        metric_cmd="$(python3 -c "import json; print(json.load(open('$manifest'))['metric_cmd'])")"
    fi

    log "measuring experiment metric..."
    local exp_val; exp_val="$(eval "$metric_cmd" 2>/dev/null | tail -1)"
    [ -n "$exp_val" ] || err "metric command returned empty"
    log "experiment metric: $exp_val"

    python3 -c "
import json
m = json.load(open('$manifest'))
m['experiment_value'] = '$exp_val'.strip()
m['measured'] = '$(date -u +%Y-%m-%dT%H:%MZ)'
m['status'] = 'measured'
json.dump(m, open('$manifest', 'w'), indent=2)
"
    cmd_compare "$name"
}

cmd_compare() {
    local name="${1:-}"
    [ -n "$name" ] || err "usage: experiment.sh compare <name>"
    local manifest="$EXP_DIR/$name.json"
    [ -f "$manifest" ] || err "experiment $name not found"
    python3 -c "
import json
m = json.load(open('$manifest'))
print(f\"experiment: {m['name']}\")
print(f\"  baseline ({m['baseline_branch']}): {m['baseline_value']}\")
print(f\"  experiment ({m['branch']}):       {m['experiment_value']}\")
try:
    b = float(m['baseline_value'])
    e = float(m['experiment_value'])
    delta = e - b
    pct = (delta / b * 100) if b else 0
    print(f\"  delta:      {delta:+g} ({pct:+.1f}%)\")
except (ValueError, TypeError):
    print('  (non-numeric metric; manual comparison)')
"
}

cmd_keep() {
    local name="${1:-}"
    [ -n "$name" ] || err "usage: experiment.sh keep <name>"
    local manifest="$EXP_DIR/$name.json"
    [ -f "$manifest" ] || err "experiment $name not found"
    local branch baseline_branch
    branch="$(python3 -c "import json; print(json.load(open('$manifest'))['branch'])")"
    baseline_branch="$(python3 -c "import json; print(json.load(open('$manifest'))['baseline_branch'])")"
    log "merging $branch into $baseline_branch..."
    git checkout "$baseline_branch" >/dev/null 2>&1 || err "checkout failed"
    git merge --no-ff "$branch" -m "Keep experiment: $name" || err "merge failed"
    python3 -c "
import json
m = json.load(open('$manifest'))
m['status'] = 'kept'
m['kept'] = '$(date -u +%Y-%m-%dT%H:%MZ)'
json.dump(m, open('$manifest', 'w'), indent=2)
"
    log "experiment $name kept; branch preserved for archeology"
}

cmd_discard() {
    local name="${1:-}"
    [ -n "$name" ] || err "usage: experiment.sh discard <name>"
    local manifest="$EXP_DIR/$name.json"
    [ -f "$manifest" ] || err "experiment $name not found"
    local branch baseline_branch
    branch="$(python3 -c "import json; print(json.load(open('$manifest'))['branch'])")"
    baseline_branch="$(python3 -c "import json; print(json.load(open('$manifest'))['baseline_branch'])")"
    git checkout "$baseline_branch" >/dev/null 2>&1 || true
    log "deleting branch $branch..."
    git branch -D "$branch" 2>/dev/null || true
    python3 -c "
import json
m = json.load(open('$manifest'))
m['status'] = 'discarded'
m['discarded'] = '$(date -u +%Y-%m-%dT%H:%MZ)'
json.dump(m, open('$manifest', 'w'), indent=2)
"
    log "experiment $name discarded"
}

cmd_list() {
    local found=0
    for f in "$EXP_DIR"/*.json; do
        [ -f "$f" ] || continue
        found=1
        python3 -c "
import json
m = json.load(open('$f'))
print(f\"  {m['name']:<24} {m['status']:<12} {m.get('baseline_value','?')} → {m.get('experiment_value','?')}\")
"
    done
    [ "$found" = "0" ] && echo "  (no experiments)"
}

case "${1:-}" in
    start)   shift; cmd_start "$@" ;;
    measure) shift; cmd_measure "$@" ;;
    compare) shift; cmd_compare "$@" ;;
    keep)    shift; cmd_keep "$@" ;;
    discard) shift; cmd_discard "$@" ;;
    list|ls) cmd_list ;;
    -h|--help|"")
        sed -n '4,22p' "$0" | sed 's/^# //; s/^#//'
        ;;
    *) err "unknown subcommand: $1" ;;
esac
