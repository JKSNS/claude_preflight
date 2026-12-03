#!/usr/bin/env bash
# gate-shim.sh - runtime-NEUTRAL pre-tool gate adapter
#
# The bundle's policy gate lives in scripts/gate/agent-gate.sh (→ cedar-eval.sh). On
# Claude Code it's wired via the PreToolUse hook. This shim is the seam for OTHER
# runtimes (opencode, Codex, Hermes, a CI step): a runtime's pre-tool-execution
# hook calls this with the proposed action and branches on the exit code. No
# policy logic lives here - it's pure translation in, neutral verdict out, so it
# can't drift from the real gate (it delegates to it)
#
# Input boundary:
#  • The payload comes from the agent, so the shim rebuilds the context itself. It
#    forces human_approved=false, sets agent and user to the adapter and picks the
#    environment, so the calling agent can't forge approval, identity or a weaker
#    environment (environment=dev) through the JSON it supplies
#  • The process env belongs to the operator. The gate environment variable (read
#    below) must be dev, staging or production; anything else, unset included,
#    falls back to production, the strictest. Like agent-gate and its engine
#    variable, the shim believes the process env, so the runtime wiring mustn't let
#    the calling agent set this process's environment, or it could weaken the env
#    or turn the engine off upstream of the shim. That's the runtime's job; the
#    shim closes the payload path, which is the one it owns
#  • Any nonzero exit from agent-gate fails closed, not only empty output
#
# Input formats (--format):
#   class   (default) stdin is the universal class-shape JSON agent-gate expects:
#             {"tool":{"name":"shell"},"request":{"command":"..."}}
#   claude  stdin is Claude Code's PreToolUse payload
#             {"tool":{"name":"Bash"},"tool_input":{"command":"..."}}
#   kv      build the action from flags (for runtimes that can only pass strings):
#             --tool shell      --command "rm -rf /"
#             --tool filesystem --op write --path "AGENTS.md"
#             --tool network    --url "https://x"
#
# Output: the agent-gate JSON verdict on stdout, verbatim
# Exit code (the part a hook branches on - distinct from agent-gate's error codes):
#   0   ALLOW - let the tool call proceed
#   10  approval required: pause and show the approval prompt to the human
#   20  DENY - block the tool call
#   3   error (bad input / gate misconfigured / gate errored) - fail CLOSED (=DENY)
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(git -C "$HERE" rev-parse --show-toplevel 2>/dev/null)"
[ -n "$PROJECT_DIR" ] || PROJECT_DIR="$(cd "$HERE/../.." && pwd)"
GATE="$PROJECT_DIR/scripts/gate/agent-gate.sh"
# Run from the bundle root, not the caller's cwd: agent-gate finds its policy
# dir from cwd, so when another runtime calls this shim from elsewhere (an
# opencode plugin, a CI step) it would look for policy/ in the wrong place and
# fail. Anchoring to the project dir makes the shim cwd-independent
cd "$PROJECT_DIR" 2>/dev/null || true

# Operator-set environment, validated against an allowlist. Anything unset/invalid
# falls back to the most restrictive ("production") - never silently honored
case "${PREFLIGHT_GATE_ENV:-}" in
    dev|staging|production) GATE_ENV="$PREFLIGHT_GATE_ENV" ;;
    *)                      GATE_ENV="production" ;;
esac
export GATE_ENV

# $1 = reason (safe: passed as data, never as a format string)
err_json() {
    REASON="$1" python3 -c 'import json,os; print(json.dumps({"allow":False,"require_approval":False,"reason":"gate-shim: "+os.environ["REASON"],"matched":[]}))'
}

FORMAT="class"; TOOL=""; COMMAND=""; OP=""; PATH_ARG=""; URL=""; QUERY=""
# Strict option parsing: every flag that takes an argument needs one, and unknown
# flags are rejected. A missing argument used to spin `shift 2` without set -e
need_val() { [ "$#" -ge 2 ] || { err_json "flag $1 needs a value" >&2; exit 3; }; }
while [ "$#" -gt 0 ]; do
    case "$1" in
        --format)  need_val "$@"; FORMAT="$2"; shift 2 ;;
        --tool)    need_val "$@"; TOOL="$2"; shift 2 ;;
        --command) need_val "$@"; COMMAND="$2"; shift 2 ;;
        --op)      need_val "$@"; OP="$2"; shift 2 ;;
        --path)    need_val "$@"; PATH_ARG="$2"; shift 2 ;;
        --url)     need_val "$@"; URL="$2"; shift 2 ;;
        --query)   need_val "$@"; QUERY="$2"; shift 2 ;;
        -h|--help) sed -n '2,40p' "${BASH_SOURCE[0]}"; exit 0 ;;
        *) err_json "unknown flag: $1" >&2; exit 3 ;;
    esac
done

if [ ! -x "$GATE" ]; then
    err_json "agent-gate.sh not found/executable at $GATE - fail closed" >&2
    exit 3
fi

# Replace the context on any caller-supplied JSON: drop forged human_approved,
# agent, user and environment. None of these may come from the calling agent's
# payload, or a caller could weaken the policy by asserting environment=dev, or
# forge approval. The operator sets the environment through the process env
# (production by default), never the payload. Keeps only tool and request
# stdin: caller JSON, stdout: rebuilt JSON (rc 0 ok, 1 bad)
sanitize() {
    python3 -c '
import json, os, sys
try:
    d = json.load(sys.stdin)
    assert isinstance(d, dict)
except Exception:
    sys.exit(1)
d["agent"]   = {"id": "adapter", "role": "agent"}
d["user"]    = {"id": "adapter"}
# the checked environment the operator set
d["context"] = {"environment": os.environ["GATE_ENV"],
                # never caller-forgeable
                "human_approved": False}
print(json.dumps(d))
'
}

RC=0
case "$FORMAT" in
    class)
        SAFE="$(sanitize)" || { err_json "input is not a JSON object - fail closed" >&2; exit 3; }
        VERDICT="$(printf '%s' "$SAFE" | "$GATE" 2>/dev/null)"; RC=$? ;;
    claude)
        # Sanitize the tool-shape too (it may carry a forged context), then let
        # agent-gate translate tool→class via --from-tool-call
        SAFE="$(sanitize)" || { err_json "input is not a JSON object - fail closed" >&2; exit 3; }
        VERDICT="$(printf '%s' "$SAFE" | "$GATE" --from-tool-call 2>/dev/null)"; RC=$? ;;
    kv)
        [ -n "$TOOL" ] || { err_json "kv format needs --tool" >&2; exit 3; }
        ACTION_JSON="$(TOOL="$TOOL" COMMAND="$COMMAND" OP="$OP" PATH_ARG="$PATH_ARG" URL="$URL" QUERY="$QUERY" python3 -c '
import json, os
req = {}
if os.environ.get("COMMAND"): req["command"] = os.environ["COMMAND"]
if os.environ.get("OP"):      req["op"] = os.environ["OP"]
if os.environ.get("PATH_ARG"):req["path"] = os.environ["PATH_ARG"]
if os.environ.get("URL"):     req["url"] = os.environ["URL"]
if os.environ.get("QUERY"):   req["query"] = os.environ["QUERY"]
print(json.dumps({
    "agent": {"id": "adapter", "role": "agent"},
    "user": {"id": "adapter"},
    "tool": {"name": os.environ["TOOL"]},
    "request": req,
    "context": {"environment": os.environ["GATE_ENV"], "human_approved": False},
}))')"
        VERDICT="$(printf '%s' "$ACTION_JSON" | "$GATE" 2>/dev/null)"; RC=$? ;;
    *)
        err_json "unknown --format $FORMAT" >&2; exit 3 ;;
esac

# Fail CLOSED on a nonzero gate exit (agent-gate exits 0 for ALL decisions; nonzero
# is an error path), and an errored gate's allow-shaped stdout doesn't count
if [ "$RC" -ne 0 ]; then
    err_json "agent-gate exited $RC (error path) - fail closed" >&2
    exit 3
fi

# Strict verdict validation: must be a JSON object with boolean allow + require_approval
if ! printf '%s' "$VERDICT" | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
    assert isinstance(d, dict)
    assert isinstance(d.get("allow"), bool)
    assert isinstance(d.get("require_approval"), bool)
except Exception:
    sys.exit(1)
' >/dev/null 2>&1; then
    err_json "gate returned non-conforming verdict - fail closed" >&2
    exit 3
fi

printf '%s\n' "$VERDICT"

# Map the verdict to a neutral exit code for the calling hook
printf '%s' "$VERDICT" | python3 -c '
import json, sys
d = json.load(sys.stdin)
if d.get("require_approval") is True:
    # require approval, checked first so approval beats a stale allow
    sys.exit(10)
if d.get("allow") is True:
    # allow
    sys.exit(0)
# deny
sys.exit(20)
'
exit $?
