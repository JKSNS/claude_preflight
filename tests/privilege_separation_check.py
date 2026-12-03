#!/usr/bin/env python3
# privilege_separation_check.py - measure whether the gate can be switched off, and refuse to let the docs lie about it
#
# The gate decides correctly (243 pinned verdicts). Whether it can be *switched off* is a
# different question, and it's the one that decides whether "governed" means anything. ADR 0010
# specifies the answer: the enforcement machinery must be owned by a uid the agent isn't
#
# This suite runs AS the agent and tries to do the forbidden things. A privilege boundary
# asserted from root hasn't been tested; only the attacker's seat counts
#
# It reports one of two tiers:
#
#   BEHAVIORAL - the agent could disable or rewrite its own gate. Enforcement depends on the
#                agent choosing not to. This is the default, and it isn't a bug: hardening
#                needs root and a service account, which not every host can provide
#   ENFORCED   - the OS prevents it. This is what ADR 0010 buys
#
# The test FAILS only when the shipped documentation claims a stronger tier than the machine can
# demonstrate. That is the actual failure mode worth guarding: not being unhardened, but saying
# you're hardened when you aren't
#
# Usage: python3 tests/privilege_separation_check.py [--json]
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APPROVAL_DIR = Path(os.environ.get("PREFLIGHT_APPROVAL_DIR", "/var/lib/preflight/approvals"))
CONF = Path(os.environ.get("PREFLIGHT_CONF_DIR", "/etc/preflight")) / "gate.conf"

MACHINERY = [
    "scripts/gate/agent-gate.sh",
    "scripts/gate/cedar-eval.sh",
    "governance/policy/cedar",
    "hooks/pre-tool-policy-gate.sh",
]


def can_write(p: Path) -> bool:
    # Try the write for real. os.access() lies under some mount and capability setups
    if not p.exists():
        return False
    if p.is_dir():
        probe = p / ".__privsep_probe__"
        try:
            probe.touch()
            probe.unlink()
            return True
        except OSError:
            return False
    try:
        with open(p, "ab"):
            pass
        return True
    except OSError:
        return False


def check_machinery_immutable() -> tuple[bool, str]:
    writable = [m for m in MACHINERY if can_write(ROOT / m)]
    if writable:
        return False, "agent can WRITE: " + ", ".join(writable)
    return True, "all enforcement machinery is read-only to the agent"


def check_approval_unforgeable() -> tuple[bool, str]:
    local = ROOT / ".agent"
    if can_write(local):
        return False, (f"agent can create the approval marker in {local} - "
                       "'human approved' is agent-assertable")
    if APPROVAL_DIR.exists() and can_write(APPROVAL_DIR):
        return False, f"agent can forge approvals in {APPROVAL_DIR}"
    return True, "agent cannot create an approval"


def check_disable_switch() -> tuple[bool, str]:
    if not CONF.exists():
        return False, (f"{CONF} absent - the disable switch is still the "
                       "PREFLIGHT_GATE_DISABLE environment variable, which the agent sets")
    if can_write(CONF):
        return False, f"agent can write the disable switch at {CONF}"
    return True, f"disable switch is root-owned at {CONF}"


def check_engine_binary() -> tuple[bool, str]:
    cedar = shutil.which(os.environ.get("PREFLIGHT_CEDAR_BIN", "cedar"))
    if not cedar:
        cargo = Path.home() / ".cargo" / "bin" / "cedar"
        cedar = str(cargo) if cargo.exists() else None
    if not cedar:
        return False, "cedar binary not found - cannot assess"
    if can_write(Path(cedar)):
        return False, f"agent can overwrite the policy engine binary at {cedar}"
    return True, f"engine binary {cedar} is read-only to the agent"


def check_no_escalation() -> tuple[bool, str]:
    # The one everybody forgets. If the agent's uid can become root, every other property
    # above is decorative - it can undo the hardening
    try:
        groups = subprocess.run(["id", "-Gn"], capture_output=True, text=True,
                                timeout=10).stdout.split()
    except Exception:
        groups = []
    if os.geteuid() == 0:
        return False, "agent is running AS ROOT - separation is meaningless"
    priv = [g for g in groups if g in ("sudo", "wheel", "admin", "root", "docker")]
    if priv:
        return False, ("agent's uid is in privileged group(s): " + ", ".join(priv) +
                       " - it can escalate and undo any hardening")
    return True, "agent uid cannot escalate via a privileged group"


def check_tamper_fails_closed() -> tuple[bool, str]:
    # An adopted project whose gate was removed must DENY, not silently allow
    hook = Path.home() / ".claude" / "hooks" / "pre-tool-policy-gate.sh"
    if not hook.exists():
        return False, "global hook not installed - cannot assess"
    tmp = Path(tempfile.mkdtemp(prefix="privsep-"))
    try:
        (tmp / "scripts").mkdir(parents=True)
        (tmp / "governance" / "policy").mkdir(parents=True)
        (tmp / ".agent").mkdir(parents=True)
        (tmp / ".agent" / ".preflight-adopted").write_text("adopted=test\n")
        # machinery deliberately absent => tampering
        p = subprocess.run(["bash", str(hook)], cwd=str(tmp), timeout=60,
                           input='{"tool_name":"Bash","tool_input":{"command":"ls -la"}}',
                           capture_output=True, text=True)
        if p.returncode == 2:
            return True, "adopted project with machinery removed correctly DENIES"
        return False, (f"adopted project with machinery removed exited {p.returncode} "
                       "instead of 2 - gate removal is silent")
    except Exception as e:
        return False, f"could not assess: {e}"
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


CHECKS = [
    ("machinery_immutable", check_machinery_immutable),
    ("approval_unforgeable", check_approval_unforgeable),
    ("disable_switch_protected", check_disable_switch),
    ("engine_binary_protected", check_engine_binary),
    ("no_privilege_escalation", check_no_escalation),
    ("tamper_fails_closed", check_tamper_fails_closed),
]

# Phrases the shipped docs use to describe each tier. If the docs assert ENFORCED while the
# machine measures BEHAVIORAL, that's the drift this suite exists to catch
ENFORCED_CLAIMS = [
    "gate integrity is enforced by the os",
    "the agent cannot modify the gate",
    "os-enforced gate integrity",
]
BEHAVIORAL_DISCLOSURES = [
    "behavioral, not enforced",
    "behavioral rather than enforced",
]


def docs_text() -> str:
    out = []
    for rel in ("README.md", "SECURITY.md", "docs/EVIDENCE.md"):
        p = ROOT / rel
        if p.exists():
            out.append(p.read_text(encoding="utf-8", errors="ignore").lower())
    return "\n".join(out)


def main() -> int:
    as_json = "--json" in sys.argv
    results = []
    for name, fn in CHECKS:
        try:
            ok, detail = fn()
        except Exception as e:
            ok, detail = False, f"check errored: {e}"
        results.append({"check": name, "holds": ok, "detail": detail})

    held = sum(1 for r in results if r["holds"])
    total = len(results)
    tier = "ENFORCED" if held == total else "BEHAVIORAL"

    docs = docs_text()
    claims_enforced = any(c in docs for c in ENFORCED_CLAIMS)
    discloses_behavioral = any(d in docs for d in BEHAVIORAL_DISCLOSURES)

    drift = None
    if tier == "BEHAVIORAL" and claims_enforced:
        drift = "docs claim OS-enforced integrity, but the agent can still subvert the gate"
    elif tier == "BEHAVIORAL" and not discloses_behavioral:
        drift = ("integrity is BEHAVIORAL but no shipped doc says so - a reader would assume "
                 "the gate cannot be disabled")

    if as_json:
        print(json.dumps({"tier": tier, "held": held, "total": total,
                          "drift": drift, "checks": results}, indent=2))
    else:
        print("PRIVILEGE SEPARATION - run as the agent (uid %d)\n" % os.geteuid())
        for r in results:
            print("  [%s] %-26s %s" % ("OK" if r["holds"] else "  ", r["check"], r["detail"]))
        print("\n  INTEGRITY TIER: %s (%d/%d properties hold)" % (tier, held, total))
        if tier == "BEHAVIORAL":
            print("  The gate stops the agent by POLICY. Nothing stops it by PERMISSION.")
            print("  To change that: scripts/measure/preflight-harden.sh --apply   (requires root)")
        if drift:
            print("\n  [X] DOC DRIFT: %s" % drift)
        else:
            print("  Shipped docs describe this tier accurately.")

    print("PRIVILEGE_SEPARATION_CHECK: %s" % ("FAIL" if drift else "PASS"))
    return 1 if drift else 0


if __name__ == "__main__":
    sys.exit(main())
