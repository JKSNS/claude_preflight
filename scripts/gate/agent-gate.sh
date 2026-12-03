#!/usr/bin/env bash
# agent-gate.sh - Query the Cedar policy engine with a normalized action input
#
# Stdin or argv: a JSON object describing the proposed action
#   {
#     "agent":   {"id": "...", "role": "..."},
#     "user":    {"id": "..."},
#     "tool":    {"name": "shell|filesystem|network|secrets|dependencies|git|deployment|review"},
#     "request": { ... tool-specific ... },
#     "context": {"environment": "dev|staging|production", "human_approved": false}
#   }
#
# Stdout: a JSON decision object
#   { "allow": <bool>, "require_approval": <bool>, "reason": "<str>", "matched": [...] }
#
# Exit code:
#   0  decision rendered (regardless of allow/deny)
#   2  no cedar binary available
#   3  malformed input or audit-log path outside project
#   4  policy directory missing
#
# Env (named in docs/COMMANDS.md under Environment variables):
#   policy dir    Path to the policy directory. Default: auto-detect
#                 (policy/ if present, else governance/policy/)
#   query         Override the query expression. Default: data.agent.decide
#   audit log     Append-only path to log decisions. Default: audits/gate.log
#                 It has to resolve to a path inside the project dir
set -uo pipefail

PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$PROJECT_DIR"

# Auto-detect the policy directory: target projects use policy/ (created by
# governance-init); the bundle dev tree itself uses governance/policy/
if [ -n "${AGENT_GATE_POLICY:-}" ]; then
    POLICY_DIR="$AGENT_GATE_POLICY"
elif [ -d "policy" ]; then
    POLICY_DIR="policy"
elif [ -d "governance/policy" ]; then
    POLICY_DIR="governance/policy"
else
    POLICY_DIR="policy"
fi
QUERY="${AGENT_GATE_QUERY:-data.agent.decide}"
AUDIT_LOG="${AGENT_GATE_AUDIT_LOG:-audits/gate.log}"

EXPLAIN=false
FROM_TOOL_CALL=false
while [ "$#" -gt 0 ]; do
    case "${1:-}" in
        --explain)         EXPLAIN=true; shift ;;
        --from-tool-call)  FROM_TOOL_CALL=true; shift ;;
        *) break ;;
    esac
done

# Cedar is the sole engine (Rego/OPA purged in ADR 0006), so no opa is needed

if [ ! -d "$POLICY_DIR" ]; then
    printf '{"allow": false, "require_approval": false, "reason": "policy directory %s missing", "matched": []}\n' "$POLICY_DIR" >&2
    exit 4
fi

# Keep the audit log path inside the project dir and reject path traversal
LOG_PARENT="$(dirname "$AUDIT_LOG")"
mkdir -p "$LOG_PARENT" 2>/dev/null || true
LOG_RESOLVED="$(cd "$LOG_PARENT" 2>/dev/null && pwd -P)/$(basename "$AUDIT_LOG")"
PROJECT_RESOLVED="$(cd "$PROJECT_DIR" && pwd -P)"
case "$LOG_RESOLVED" in
    "$PROJECT_RESOLVED"/*) ;;
    *)
        printf '{"allow": false, "require_approval": false, "reason": "audit log path resolves outside project: %s", "matched": []}\n' "$LOG_RESOLVED" >&2
        exit 3
        ;;
esac

if [ "$#" -gt 0 ] && [ -f "$1" ]; then
    INPUT_JSON="$(cat "$1")"
else
    INPUT_JSON="$(cat)"
fi

if ! echo "$INPUT_JSON" | python3 -c "import json,sys; json.load(sys.stdin)" >/dev/null 2>&1; then
    printf '{"allow": false, "require_approval": false, "reason": "input is not valid JSON", "matched": []}\n' >&2
    exit 3
fi

# --from-tool-call: translate Claude Code's PreToolUse hook payload shape
# (e.g. {"tool":{"name":"Bash"},"tool_input":{"command":"..."}}) into the
# class-shaped JSON the policies expect ({"tool":{"name":"shell"},
# "request":{...}}). The dispatcher expects the class shape but Claude's hook
# produces the tool shape; this flag closes the gap
if [ "$FROM_TOOL_CALL" = "true" ]; then
    INPUT_JSON="$(echo "$INPUT_JSON" | python3 -c '
import json, sys
d = json.load(sys.stdin)
tn = (d.get("tool") or {}).get("name", "")
ti = d.get("tool_input") or {}
# Map Claude Code tool name → policy class
CLASS = {
    "Bash":       ("shell",      {"command": ti.get("command", "")}),
    "Edit":       ("filesystem", {"op": "edit",  "path": ti.get("file_path", "")}),
    "Write":      ("filesystem", {"op": "write", "path": ti.get("file_path", "")}),
    "MultiEdit":  ("filesystem", {"op": "edit",  "path": ti.get("file_path", "")}),
    "NotebookEdit":("filesystem",{"op": "edit",  "path": ti.get("file_path", "")}),
    "Read":       ("filesystem", {"op": "read",  "path": ti.get("file_path", "")}),
    "Glob":       ("filesystem", {"op": "read",  "path": ti.get("path", "")}),
    "Grep":       ("filesystem", {"op": "read",  "path": ti.get("path", "")}),
    "WebFetch":   ("network",    {"url": ti.get("url", "")}),
    "WebSearch":  ("network",    {"query": ti.get("query", "")}),
}
cls, req = CLASS.get(tn, ("unknown", ti))
# Preserve any agent/user/context fields the caller already set
out = {
    "agent":   d.get("agent",   {"id": "claude-code", "role": "agent"}),
    "user":    d.get("user",    {"id": "interactive"}),
    "tool":    {"name": cls},
    "request": req,
    "context": d.get("context", {"environment": "dev", "human_approved": False}),
}
print(json.dumps(out))
' 2>/dev/null)"
    if [ -z "$INPUT_JSON" ]; then
        printf '{"allow": false, "require_approval": false, "reason": "--from-tool-call: translation failed", "matched": []}\n' >&2
        exit 3
    fi
fi

if [ "$EXPLAIN" = "true" ]; then
    # Cedar-only: show the decision and the tokenized context it matched on. Full
    # rule-by-rule tracing was an OPA feature; cedar-eval emits the decision and
    # the matched context, which is the part you act on
    echo "$INPUT_JSON" | "$PROJECT_DIR/scripts/gate/cedar-eval.sh" 2>&1
    exit 0
fi

# Cedar dispatcher
# All gateable tool classes (shell/filesystem/network/secrets/dependencies/git/
# deployment/upstream/review) route through scripts/gate/cedar-eval.sh by default
# Cedar is the sole engine (ADR 0006). There's no OPA rollback or shadow path; the
# Rego/OPA bundle was purged in ADR 0006, and setting the engine to permit-all is
# the only override, for tests
#
# The older review-only engine variable still overrides review on its own; the
# engine variable applies bundle-wide
ENGINE="${PREFLIGHT_POLICY_ENGINE:-cedar}"
ENGINE_REVIEW="${PREFLIGHT_POLICY_ENGINE_REVIEW:-$ENGINE}"

IS_GATEABLE_INPUT="$(echo "$INPUT_JSON" | python3 -c "
import json,sys
try:
    d = json.load(sys.stdin)
    tool = (d.get('tool') or {}).get('name', '')
    has_change_class = 'change_class' in (d.get('request') or {})
    gateable = {'shell','filesystem','network','secrets','dependencies','git','deployment','upstream','review'}
    print('1' if tool in gateable or has_change_class else '0')
except Exception:
    print('0')
" 2>/dev/null)"

# Per-class engine: review can be overridden on its own
TOOL_NAME="$(echo "$INPUT_JSON" | python3 -c "
import json,sys
try: print((json.load(sys.stdin).get('tool') or {}).get('name', ''))
except: print('')
" 2>/dev/null)"
if [ "$TOOL_NAME" = "review" ]; then
    EFFECTIVE_ENGINE="$ENGINE_REVIEW"
else
    EFFECTIVE_ENGINE="$ENGINE"
fi

if [ "$IS_GATEABLE_INPUT" = "1" ]; then
    DECISION="$(echo "$INPUT_JSON" | "$PROJECT_DIR/scripts/gate/cedar-eval.sh" 2>/dev/null)"
    # Fail closed on empty or invalid engine output. A missing cedar-eval.sh or
    # cedar bundle used to allow everything silently
    if [ -z "$DECISION" ] || ! echo "$DECISION" | python3 -c "import json,sys; d=json.load(sys.stdin); assert 'allow' in d" >/dev/null 2>&1; then
        DECISION='{"allow": false, "require_approval": false, "reason": "cedar engine returned empty/invalid - fail-closed. Check scripts/gate/cedar-eval.sh + governance/policy/cedar/ are installed", "matched": []}'
    fi
    TS="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    INPUT_HASH="$(echo "$INPUT_JSON" | sha256sum | awk '{print $1}')"
    printf '%s\t%s\t%s\n' "$TS" "$INPUT_HASH" "$DECISION" >> "$LOG_RESOLVED"
    echo "$DECISION"
    exit 0
fi

# Non-gateable input isn't a governed tool class - pass through. Cedar is the
# sole engine; the Rego/OPA shadow and fallback paths were purged in ADR 0006,
# and ADR 0002 (dual-engine) is superseded
DECISION='{"allow": true, "require_approval": false, "reason": "not a gateable tool class", "matched": []}'
TS="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
INPUT_HASH="$(echo "$INPUT_JSON" | sha256sum | awk '{print $1}')"
printf '%s\t%s\t%s\n' "$TS" "$INPUT_HASH" "$DECISION" >> "$LOG_RESOLVED"
echo "$DECISION"
