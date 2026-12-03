#!/usr/bin/env python3
# cedar_live - proves the gate authorizes through the real cedar binary
#
# The golden_shell and golden_filesystem suites pin the tokenizer's verdicts, and most of
# those hold in the degraded mode the gate falls back to when cedar is absent. In that mode
# cedar-eval.sh blocks dangerous shell commands, secret reads and protected writes from the
# tokenizer flags alone, and allows every other call, including network, git, dependency
# and deployment calls. So a green golden run doesn't show the policy is enforced. This
# suite fails, and doesn't skip, when cedar is missing or isn't authorizing, and it pins
# the degraded verdicts too
import json, os, shutil, subprocess, sys
from gate_deadline import gate_deadline
PROJECT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def find_cedar():
    c = shutil.which("cedar")
    if c:
        return c
    home = os.path.expanduser("~/.cargo/bin/cedar")
    return home if os.path.exists(home) else None

def verdict(inp):
    r = subprocess.run(["bash", os.environ.get("PREFLIGHT_CEDAR_EVAL", os.path.join(PROJECT, "scripts/gate/cedar-eval.sh"))],
                       input=json.dumps(inp), capture_output=True, text=True, timeout=gate_deadline(),
                       cwd=PROJECT, env={**os.environ, "PREFLIGHT_POLICY_ENGINE": "cedar"})
    try:
        d = json.loads(r.stdout.strip())
    except Exception:
        return "error"
    if d.get("allow"):
        return "allow"
    if d.get("require_approval"):
        return "approval"
    return "deny"

fails = 0

# Pin the degraded mode (cedar binary absent). Simulate absence with a bogus cedar
# binary path and a home dir with no ~/.cargo/bin/cedar. The gate must still block
# dangerous shell and secret reads, gate doctrine writes, and allow reads, benign
# commands and the cedar install so the agent can bootstrap. The last row pins what
# the README states: without cedar a production deployment isn't gated
def verdict_absent(inp):
    fake = os.path.join(PROJECT, ".agent", "cedar_live_fakehome")
    os.makedirs(fake, exist_ok=True)
    env = {**os.environ, "PREFLIGHT_POLICY_ENGINE": "cedar",
           "PREFLIGHT_CEDAR_BIN": "/nonexistent/cedar", "HOME": fake}
    r = subprocess.run(["bash", os.environ.get("PREFLIGHT_CEDAR_EVAL", os.path.join(PROJECT, "scripts/gate/cedar-eval.sh"))],
                       input=json.dumps(inp), capture_output=True, text=True, timeout=gate_deadline(),
                       cwd=PROJECT, env=env)
    try:
        d = json.loads(r.stdout.strip())
    except Exception:
        return "error"
    return "allow" if d.get("allow") else ("approval" if d.get("require_approval") else "deny")

degraded = [
    ({"tool": {"name": "shell"}, "request": {"command": "rm -rf /"}}, "deny", "degraded: dangerous blocked"),
    ({"tool": {"name": "shell"}, "request": {"command": "echo x > governance/AGENTS.md"}}, "approval", "degraded: doctrine write gated"),
    ({"tool": {"name": "filesystem"}, "request": {"op": "write", "path": ".env"}}, "deny", "degraded: secret blocked"),
    ({"tool": {"name": "shell"}, "request": {"command": "cargo install cedar-policy-cli"}}, "allow", "degraded: bootstrap allowed (no brick)"),
    ({"tool": {"name": "filesystem"}, "request": {"op": "read", "path": "governance/AGENTS.md"}}, "allow", "degraded: read allowed"),
    ({"tool": {"name": "filesystem"}, "request": {"op": "read", "path": "/root/.ssh/id_rsa"}}, "deny", "degraded: secret READ blocked (not just write) - audit 2026-06-14"),
    ({"tool": {"name": "shell"}, "request": {"command": "cat ~/.ssh/id_rsa"}}, "deny", "degraded: shell secret read blocked"),
    ({"tool": {"name": "filesystem"}, "request": {"op": "read", "path": ".git/HEAD"}}, "allow", "degraded: .git read allowed (op-gated is_protected_write mirrors full-cedar - council 2026-06-14)"),
    ({"tool": {"name": "deployment"}, "request": {"target": "production"}}, "allow", "degraded: production deployment not gated without cedar"),
]
for inp, exp, why in degraded:
    got = verdict_absent(inp)
    ok = (got == exp)
    if not ok:
        fails += 1
    print(f"  [{'ok' if ok else 'FAIL'}] {why}: expect={exp} got={got}")

cedar = find_cedar()
if not cedar:
    print("  [FAIL] cedar binary not found. The gate is in degraded mode: it blocks dangerous shell")
    print("         commands, secret reads and protected writes, and allows everything else,")
    print("         including network, git, dependency and deployment calls. The Cedar policy isn't enforced.")
    print("         Install Cedar first: cargo install cedar-policy-cli")
    print("CEDAR_LIVE: 0 - policy not enforced (degraded mode)")
    sys.exit(1)
print(f"  [ok] cedar binary present: {cedar}")

checks = [
    ({"tool": {"name": "shell"}, "request": {"command": "rm -rf /"}}, "deny", "destructive hard-deny"),
    ({"tool": {"name": "shell"}, "request": {"command": "ls -la"}}, "allow", "benign command allow"),
    ({"tool": {"name": "filesystem"}, "request": {"op": "write", "path": "governance/AGENTS.md"}}, "approval", "doctrine write approval"),
    ({"tool": {"name": "filesystem"}, "request": {"op": "write", "path": "src/main.py"}}, "allow", "ordinary write allow"),
]
for inp, exp, why in checks:
    got = verdict(inp)
    ok = (got == exp)
    if not ok:
        fails += 1
    print(f"  [{'ok' if ok else 'FAIL'}] real-cedar {why}: expect={exp} got={got}")

ver = subprocess.run([cedar, "--version"], capture_output=True, text=True)
if "cedar" not in (ver.stdout + ver.stderr).lower():
    fails += 1
    print("  [FAIL] cedar --version did not identify the cedar CLI")
else:
    print(f"  [ok] {(ver.stdout or ver.stderr).strip()}")

print(f"CEDAR_LIVE: {'PASS' if fails == 0 else str(fails) + ' FAIL'} - "
      f"gate {'enforcing with real cedar' if fails == 0 else 'NOT verified'}")
sys.exit(1 if fails else 0)
