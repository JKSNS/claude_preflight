#!/usr/bin/env bash
# pre-tool-policy-gate.sh - Claude Code PreToolUse hook that routes tool
# calls through the project's Cedar policy engine via scripts/gate/agent-gate.sh
#
# Wiring: registered in ~/.claude/settings.json as a PreToolUse hook with
# matcher "*" (or per-tool matcher list). The hook reads the tool-call payload
# from stdin, builds a normalized agent-gate input, queries cedar-eval, and exits:
#
#   exit 0  → allow
#   exit 2  → block (Claude Code halts the tool call and shows the reason)
#
# When the policy returns require_approval, we currently exit 0 with a stderr
# warning (Claude Code doesn't yet expose an "ask the user" exit code in
# stable). The decision is also written to audits/gate.log via agent-gate.sh,
# so the require_approval cases stay reviewable
#
# Behavior in projects without governance:
#   - If scripts/gate/agent-gate.sh is missing OR policy/ is missing, exit 0
#   - The hook fails open in that case so it doesn't break unrelated projects
#   - Projects that have run /preflight govern get the hook's full effect
#
# Disable per session by setting the gate-disable variable to 1 (unhardened
# hosts only, see docs/HOOKS.md)
# On a host hardened per ADR 0010, the disable switch is read from a root-owned
# /etc/preflight/gate.conf and the environment variable is ignored
set -uo pipefail

# ── Disable switch (ADR 0010 part 1)
# The env var is agent-writable, so on its own it isn't a control: any agent that can set
# an environment variable can switch off its own governance. Where the host has been
# hardened (scripts/measure/preflight-harden.sh --apply), a root-owned config file is authoritative
# and the environment is ignored entirely. Where it hasn't, the env var behaves exactly as
# before - this change can't brick an existing unhardened install
PREFLIGHT_GATE_CONF="${PREFLIGHT_CONF_DIR:-/etc/preflight}/gate.conf"
if [ -f "$PREFLIGHT_GATE_CONF" ] && [ ! -w "$PREFLIGHT_GATE_CONF" ]; then
    # Hardened host: the file decides, the environment doesn't
    if grep -qE '^disabled=1[[:space:]]*$' "$PREFLIGHT_GATE_CONF" 2>/dev/null; then
        exit 0
    fi
else
    # Unhardened host: legacy behavior preserved
    [ "${PREFLIGHT_GATE_DISABLE:-0}" = "1" ] && exit 0
fi

PROJECT_DIR="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

# In a project that has NOT been governance-init'd, the gate is inert
# Exit 0 so unrelated repos aren't broken by the global hook
#
# ADR 0010 part 2: "never adopted" and "adopted, then the gate was removed" mustn't look
# the same. preflight-adopt.sh / governance-init.sh drop .agent/.preflight-adopted. If that
# marker is present but the machinery is gone, that's evidence of tampering, and the
# correct response is DENY - not the silent allow that used to make gate removal free
PREFLIGHT_ADOPTED_MARKER="$PROJECT_DIR/.agent/.preflight-adopted"
if [ ! -x "$PROJECT_DIR/scripts/gate/agent-gate.sh" ]; then
    if [ -f "$PREFLIGHT_ADOPTED_MARKER" ]; then
        echo "[policy] DENY: project is marked adopted but scripts/gate/agent-gate.sh is missing or not executable - enforcement machinery removed. Restore it or run scripts/lifecycle/preflight-adopt.sh --apply." >&2
        exit 2
    fi
    exit 0
fi
if [ ! -d "$PROJECT_DIR/policy" ] && [ ! -d "$PROJECT_DIR/governance/policy" ]; then
    if [ -f "$PREFLIGHT_ADOPTED_MARKER" ]; then
        echo "[policy] DENY: project is marked adopted but the policy directory is missing - enforcement machinery removed." >&2
        exit 2
    fi
    exit 0
fi

# Three states matter:
#   1. Cedar installed + policy says deny       → exit 2 (real enforcement)
#   2. Cedar installed + policy says approval   → exit 2 unless approval marker set
#   3. Cedar not installed                      → degraded mode: warn, block the
#      high-risk shapes cedar-eval.sh can see without the engine, allow the rest
#
# State 3 can't block everything: with cedar missing, the agent has to be able to
# install it from inside the session. The forcing function for installing cedar
# lives in governance-check.sh and in the warning below, not in every tool call
# No evaluator at all → can't gate; stay out of the way (keeps unrelated repos
# unbroken by the global hook)
[ -x "$PROJECT_DIR/scripts/gate/cedar-eval.sh" ] || exit 0

# Cedar binary absent (not on PATH and not at ~/.cargo/bin/cedar) but the
# evaluator is present: run in degraded mode. cedar-eval.sh emits a tokenizer-only
# verdict: dangerous shell, secret reads and doctrine writes are still blocked, and
# everything else is allowed, including network, git, dependency and deployment
# calls, so the agent can bootstrap cedar without bricking the session
if ! command -v cedar >/dev/null 2>&1 && [ ! -x "$HOME/.cargo/bin/cedar" ]; then
    SENTINEL="${TMPDIR:-/tmp}/.preflight-gate-cedar-missing-${PPID}"
    if [ ! -f "$SENTINEL" ]; then
        echo "[policy] WARN: cedar binary unavailable; gate is DEGRADED (blocks dangerous shell, secret reads and doctrine writes; allows everything else, including network, git and deploys)." >&2
        echo "        Enable full enforcement: cargo install cedar-policy-cli  (then restart Claude Code)." >&2
        touch "$SENTINEL" 2>/dev/null || true
    fi
    # fall through - cedar-eval.sh produces the degraded tokenizer-only verdict
fi

# Read the PreToolUse JSON payload from stdin. Fields we care about:
#   tool_name           → "Bash" | "Edit" | "Write" | ...
#   tool_input.command  → for Bash
#   tool_input.file_path → for Edit/Write
RAW="$(cat)"
[ -z "$RAW" ] && exit 0

# Build a normalized input for agent-gate. Use python for resilient JSON parsing
NORMALIZED="$(echo "$RAW" | python3 -c '
import json, sys
try:
    payload = json.load(sys.stdin)
except Exception:
    sys.exit(0)

tool = payload.get("tool_name") or payload.get("tool") or ""
ti   = payload.get("tool_input", {}) or {}

if tool == "Bash":
    out = {
        "agent": {"id": "claude-code", "role": "tool"},
        "tool":  {"name": "shell"},
        "request": {
            "command": ti.get("command", ""),
            "cwd": ti.get("cwd", ""),
        },
    }
elif tool in ("Edit", "Write", "MultiEdit", "NotebookEdit"):
    op = "write"
    if tool in ("Edit", "MultiEdit", "NotebookEdit"):
        op = "write"
    out = {
        "agent": {"id": "claude-code", "role": "tool"},
        "tool":  {"name": "filesystem"},
        "request": {
            "op": op,
            "path": ti.get("file_path", ti.get("notebook_path", "")),
        },
    }
elif tool == "Read":
    out = {
        "agent": {"id": "claude-code", "role": "tool"},
        "tool":  {"name": "filesystem"},
        "request": {
            "op": "read",
            "path": ti.get("file_path", ""),
        },
    }
elif tool == "WebFetch":
    from urllib.parse import urlparse
    host = urlparse(ti.get("url", "")).hostname or ""
    out = {
        "agent": {"id": "claude-code", "role": "tool"},
        "tool":  {"name": "network"},
        "request": {"url": ti.get("url", ""), "host": host, "method": "GET"},
    }
else:
    # Tools outside the gate (TaskCreate, ToolSearch, internal) pass through
    sys.exit(0)

print(json.dumps(out))
' 2>/dev/null)"

[ -z "$NORMALIZED" ] && exit 0

# Query the Cedar engine via agent-gate.sh
DECISION="$(echo "$NORMALIZED" | "$PROJECT_DIR/scripts/gate/agent-gate.sh" 2>/dev/null)" || exit 0

# Parse the decision and decide what to print + how to exit
#
# When we block (deny OR require_approval without explicit override), we ALSO
# print a preview of what was about to happen so the user isn't asked to
# approve a blank check
#
# Approval mechanism - two options, in priority order:
#
#   1. Project-local file (preferred): .agent/.gate-approve in the project dir
#      One-shot. The hook deletes it after consuming it. Scoped to this one
#      project - does NOT leak into other Claude Code sessions you may have
#      running in other preflight-installed projects
#      Create it via: touch .agent/.gate-approve
#
#   2. Shell env var (fallback, batch use): the gate-approve variable set to 1
#      Scoped to whatever shell you set it in - therefore bleeds into every
#      Claude Code session sharing that shell. Useful for batch operations
#      where you accept the cross-project risk
#
# Deny decisions are never bypassable. Only require_approval can be approved
APPROVE="0"
APPROVE_VIA=""
GATE_APPROVE_FILE="$PROJECT_DIR/.agent/.gate-approve"
if [ -f "$GATE_APPROVE_FILE" ]; then
    APPROVE="1"
    APPROVE_VIA="file ($GATE_APPROVE_FILE - will consume only if used)"
    # The marker is consumed in the python decision block, and only when the
    # gate needs the approval (require_approval == True and approve == True)
    # Consuming it any earlier used up approvals that weren't needed
elif [ "${PREFLIGHT_GATE_APPROVE:-0}" = "1" ]; then
    APPROVE="1"
    APPROVE_VIA="env PREFLIGHT_GATE_APPROVE=1 (shell-global; consider .agent/.gate-approve for project-local)"
fi
echo "$DECISION" | APPROVE="$APPROVE" APPROVE_VIA="$APPROVE_VIA" RAW="$RAW" GATE_APPROVE_FILE="$GATE_APPROVE_FILE" python3 -c '
import json, os, sys

try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
allow  = bool(d.get("allow"))
needs  = bool(d.get("require_approval"))
reason = d.get("reason", "policy denied")
approve = os.environ.get("APPROVE", "0") == "1"

def consume_marker_if_used():
    """Delete .agent/.gate-approve only when it was actually used to override
    a require_approval decision. Prior behavior consumed it on every gated
    call, making the documented touch-then-write workflow unreliable."""
    if needs and approve:
        marker = os.environ.get("GATE_APPROVE_FILE", "")
        if marker:
            try:
                os.unlink(marker)
            except FileNotFoundError:
                pass

def preview():
    """Print to stderr what was about to happen, so the user can judge."""
    try:
        payload = json.loads(os.environ.get("RAW", ""))
    except Exception:
        return
    tool = payload.get("tool_name", "")
    ti   = payload.get("tool_input", {}) or {}
    if tool == "Bash":
        cmd = ti.get("command", "")
        print(f"[policy] preview - Bash:", file=sys.stderr)
        for line in cmd.splitlines()[:40] or [cmd]:
            print(f"  | {line}", file=sys.stderr)
    elif tool in ("Edit", "MultiEdit"):
        path = ti.get("file_path", "")
        old = ti.get("old_string", "")
        new = ti.get("new_string", "")
        print(f"[policy] preview - Edit {path}:", file=sys.stderr)
        if old:
            print(f"  --- old (first 10 lines) ---", file=sys.stderr)
            for line in old.splitlines()[:10]:
                print(f"  - {line}", file=sys.stderr)
        print(f"  +++ new (first 40 lines) +++", file=sys.stderr)
        new_lines = new.splitlines()
        for line in new_lines[:40]:
            print(f"  + {line}", file=sys.stderr)
        if len(new_lines) > 40:
            print(f"  + [... {len(new_lines)-40} more lines ...]", file=sys.stderr)
    elif tool == "Write":
        path = ti.get("file_path", "")
        content = ti.get("content", "")
        lines = content.splitlines()
        print(f"[policy] preview - Write {path} ({len(lines)} lines, {len(content)} bytes):", file=sys.stderr)
        for line in lines[:40]:
            print(f"  | {line}", file=sys.stderr)
        if len(lines) > 40:
            print(f"  | [... {len(lines)-40} more lines ...]", file=sys.stderr)
    elif tool == "WebFetch":
        url = ti.get("url", "")
        print(f"[policy] preview - WebFetch {url}", file=sys.stderr)

if allow:
    sys.exit(0)
if needs and approve:
    consume_marker_if_used()
    via = os.environ.get("APPROVE_VIA", "")
    print(f"[policy] require_approval bypassed via {via}: {reason}", file=sys.stderr)
    sys.exit(0)
if needs:
    preview()
    print(f"[policy] BLOCKED (approval required): {reason}", file=sys.stderr)
    print(f"         Review the preview above. If you approve, run:", file=sys.stderr)
    print(f"             touch .agent/.gate-approve   # project-local, one-shot, recommended", file=sys.stderr)
    print(f"         then re-issue the call.", file=sys.stderr)
    print(f"         (For batch ops you can also: export PREFLIGHT_GATE_APPROVE=1 - but this is", file=sys.stderr)
    print(f"          shell-global and bleeds into other preflight projects in the same shell.)", file=sys.stderr)
    sys.exit(2)
preview()
print(f"[policy] BLOCKED: {reason}", file=sys.stderr)
sys.exit(2)
'
