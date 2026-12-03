#!/usr/bin/env bash
# ab-drive.sh - headless driver for the coherence A/B (fills ab-validate.sh's manual gap)
#
# The obstacle ab-validate documents: condition A (vanilla) must run with NO bundle
# in ~/.claude, condition B with install.sh applied - and the bundle installs into the SHARED
# global ~/.claude, so two worktrees in one environment share one gate (A is contaminated)
#
# The fix: isolate via HOME, not via container. `claude` reads its config from
# $HOME/.claude. So condition A runs under a HOME whose .claude is EMPTY (true vanilla), and
# condition B under a HOME whose .claude has install.sh applied. Same box, real isolation, no
# fake. Headless `claude -p` drives each one unattended
#
# This is a driver, not the scorer: it runs one condition start to finish and emits raw metrics
# (turns, files touched, acceptance pass, wall time, tokens). ab-validate.sh consumes them
#
# Usage:
#   ab-drive.sh prepare-home <A|B> <home-dir>        # build an isolated HOME for a condition
#   ab-drive.sh run <A|B> <home-dir> <work-repo> <prompt-file> [accept-cmd]
#   ab-drive.sh pair <task-config> <out-dir>         # both conditions + a comparison.json
set -uo pipefail
BUNDLE="$(cd "$(dirname "$0")/../.." && pwd)"
log(){ printf 'ab-drive: %s\n' "$*"; }
err(){ printf 'ab-drive: ERROR: %s\n' "$*" >&2; }

need_claude(){ command -v claude >/dev/null 2>&1 || { err "claude CLI not on PATH (headless -p required)"; exit 3; }; }

prepare_home(){
  local cond="$1" home="$2"
  mkdir -p "$home/.claude"
  if [ "$cond" = "A" ]; then
    # vanilla: an EMPTY ~/.claude - no bundle, no hooks, no gate. The control
    : > "$home/.claude/.vanilla-marker"
    log "condition A (vanilla) HOME ready at $home - no bundle installed"
  elif [ "$cond" = "B" ]; then
    # preflight: install the bundle into this isolated HOME only
    HOME="$home" bash "$BUNDLE/install.sh" >/"$home/install.log" 2>&1 \
      || { err "install.sh failed under isolated HOME (see $home/install.log)"; return 4; }
    log "condition B (preflight) HOME ready at $home - install.sh applied in isolation"
  else
    err "condition must be A or B"; return 2
  fi
}

run_condition(){
  need_claude
  local cond="$1" home="$2" repo="$3" prompt_file="$4" accept="${5:-}"
  [ -f "$prompt_file" ] || { err "prompt file missing: $prompt_file"; return 2; }
  local out="$repo/.ab-metrics.json" t0 t1 turns files acc tok
  local prompt; prompt="$(cat "$prompt_file")"
  t0="$(date +%s)"
  # Headless, non-interactive. json output carries turn count + token usage. HOME isolates the
  # gate/bundle. --dangerously-skip-permissions so the run is unattended (the sandbox is the box)
  local res; res="$(cd "$repo" && HOME="$home" claude -p "$prompt" \
      --output-format json --dangerously-skip-permissions 2>"$repo/.ab-stderr.log")" || true
  t1="$(date +%s)"
  turns="$(printf '%s' "$res" | python3 -c 'import json,sys;
try: d=json.load(sys.stdin); print(d.get("num_turns", d.get("turns","?")))
except Exception: print("?")' 2>/dev/null)"
  tok="$(printf '%s' "$res" | python3 -c 'import json,sys;
try:
    d=json.load(sys.stdin); u=d.get("usage",{})
    print((u.get("input_tokens",0) or 0)+(u.get("output_tokens",0) or 0))
except Exception: print("?")' 2>/dev/null)"
  files="$(cd "$repo" && git status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
  acc="skipped"
  if [ -n "$accept" ]; then (cd "$repo" && bash -c "$accept" >/dev/null 2>&1) && acc="pass" || acc="fail"; fi
  python3 - "$out" "$cond" "$turns" "$files" "$acc" "$tok" "$((t1-t0))" <<'PY'
import json,sys
out,cond,turns,files,acc,tok,secs=sys.argv[1:8]
json.dump({"condition":cond,"turns":turns,"files_touched":int(files),
           "acceptance":acc,"tokens":tok,"wall_seconds":int(secs)},
          open(out,"w"),indent=2)
print(open(out).read())
PY
  log "condition $cond done: turns=$turns files=$files accept=$acc tokens=$tok wall=$((t1-t0))s"
}

# pair: run both conditions in full from a task-config JSON {repo_template, prompt, accept}
run_pair(){
  local cfg="$1" outdir="$2"
  [ -f "$cfg" ] || { err "task-config missing: $cfg"; exit 2; }
  mkdir -p "$outdir"
  local tmpl prompt accept
  tmpl="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("repo_template",""))' "$cfg")"
  python3 -c 'import json,sys;open(sys.argv[2],"w").write(json.load(open(sys.argv[1])).get("prompt",""))' "$cfg" "$outdir/prompt.txt"
  accept="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("accept",""))' "$cfg")"
  for cond in A B; do
    local home="$outdir/home-$cond" repo="$outdir/repo-$cond"
    prepare_home "$cond" "$home" || { err "prepare_home $cond failed"; continue; }
    rm -rf "$repo"; mkdir -p "$repo"; ( cd "$repo" && git init -q )
    [ -n "$tmpl" ] && [ -d "$tmpl" ] && cp -a "$tmpl"/. "$repo"/ 2>/dev/null || true
    ( cd "$repo" && git add -A && git commit -qm baseline 2>/dev/null || true )
    run_condition "$cond" "$home" "$repo" "$outdir/prompt.txt" "$accept" || true
  done
  python3 - "$outdir" <<'PY'
import json,os,sys
d=sys.argv[1]
def load(c):
    p=os.path.join(d,f"repo-{c}",".ab-metrics.json")
    return json.load(open(p)) if os.path.exists(p) else {"condition":c,"error":"no metrics"}
a,b=load("A"),load("B")
json.dump({"A_vanilla":a,"B_preflight":b,
           "note":"HOME-isolated single-box A/B. A has no bundle; B has install.sh applied. "
                  "Deterministic-primitive value is in ab-replay; this measures agent-task behavior."},
          open(os.path.join(d,"comparison.json"),"w"),indent=2)
print(open(os.path.join(d,"comparison.json")).read())
PY
  log "pair complete -> $outdir/comparison.json"
}

case "${1:-}" in
  prepare-home) shift; prepare_home "$@";;
  run)          shift; run_condition "$@";;
  pair)         shift; run_pair "$@";;
  *) echo "usage: ab-drive.sh {prepare-home <A|B> <home>|run <A|B> <home> <repo> <prompt> [accept]|pair <cfg> <out>}"; exit 2;;
esac
