#!/usr/bin/env bash
# hermes-gate.sh - Hermes per-runtime adapter for the claude_preflight policy gate
#
# The SECOND concrete per-runtime adapter (after the opencode plugin). Thin glue, no policy
# logic - it mirrors ./opencode-gate.js: classify the tool call → run the runtime-neutral
# gate-shim → block on DENY/APPROVAL/error, allow on 0
#
# Wiring: register under the `hooks:` block of Hermes cli-config.yaml for `pre_tool_call`
# Hermes feeds Claude-shaped stdin {hook_event_name, tool_name, tool_input, cwd} and consumes
# {"decision":"block","reason":...} on stdout (Hermes normalizes decision:block→action:block)
#
# Design note: use gate-shim `--format kv` with an
# explicit classify, the pattern the opencode plugin proves live, not `--format claude`. The
# kv path is unambiguous about the Cedar class and doesn't depend on Hermes tool_name values
# matching Claude's, which is the wire-format detail to confirm at ratify against your Hermes
#
# Limits (not full parity, but faithful enforcement):
#  • Hermes pre_tool_call is block/allow only (no approval state) → require-approval collapses
#    to block + route-to-ratify. Nothing dangerous runs; it isn't Claude Code's pause-approve
#  • Context re-injection belongs on pre_llm_call (Hermes discards on_session_start returns in
#    conversation_loop.py); wire session-shim there, separately
#  • subagent_stop contract is per-subagent, best-effort, not a top-level turn veto
#  • Enforcement covers only calls Hermes dispatches as native tool-calls (same as opencode)
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GATE_SHIM="${PREFLIGHT_GATE_SHIM:-}"
if [ -z "$GATE_SHIM" ]; then
    root="$(git -C "$HERE" rev-parse --show-toplevel 2>/dev/null || echo "$HERE")"
    GATE_SHIM="$root/scripts/adapters/gate-shim.sh"
fi
[ -x "$GATE_SHIM" ] || { echo '{"decision":"block","reason":"preflight gate-shim missing - failing closed"}'; exit 0; }

PAYLOAD="$(cat)"
jget() { printf '%s' "$PAYLOAD" | python3 -c "import json,sys;d=json.load(sys.stdin);ti=d.get('tool_input',{});print(($1) or '')" 2>/dev/null; }

event="$(jget "d.get('hook_event_name','')")"
# only pre_tool_call gates; other seams wired elsewhere
[ "$event" = "pre_tool_call" ] || exit 0

tool="$(jget "d.get('tool_name','')")"
emit_block() { REASON="$1" python3 -c 'import json,os;print(json.dumps({"decision":"block","reason":os.environ["REASON"]}))'; }

# Classify Hermes tool_name → Cedar class (mirrors opencode-gate.js classify()). Unmapped tools
# aren't gateable classes → pass through, exactly as the gate itself passes them
case "$tool" in
    terminal|bash|shell)
        set -- --format kv --tool shell --command "$(jget "ti.get('command','')")" ;;
    write|file-write|create)
        set -- --format kv --tool filesystem --op write --path "$(jget "ti.get('path',ti.get('file_path',''))")" ;;
    edit|patch|file-edit)
        set -- --format kv --tool filesystem --op edit --path "$(jget "ti.get('path',ti.get('file_path',''))")" ;;
    webfetch|fetch|web-fetch)
        set -- --format kv --tool network --url "$(jget "ti.get('url','')")" ;;
    *)
        exit 0 ;;
esac

verdict="$("$GATE_SHIM" "$@" 2>/dev/null)"; code=$?
case "$code" in
    # allow, silently
    0)  exit 0 ;;
    # Hermes has no approval state
    10) emit_block "REQUIRES HUMAN APPROVAL - routed to ratify queue: $verdict" ;;
    20) emit_block "DENIED by policy gate - $verdict" ;;
    *)  emit_block "gate error - failing closed - $verdict" ;;
esac
exit 0
