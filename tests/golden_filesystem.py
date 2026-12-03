#!/usr/bin/env python3
# Golden test corpus for the filesystem tokenizer in scripts/gate/cedar-eval.sh
#
# Mirror of golden_shell.py for the filesystem class. Pins expected verdicts
# on tricky path patterns - secret-shaped basenames, sensitive system paths,
# protected git internals, approval-gated sensitive files, and edge-allow
# cases that look risky but aren't
#
# Source of truth: scripts/gate/cedar-eval.sh `tokenize_filesystem` (Rego purged - ADR 0006)
#
# Add a row whenever cedar-eval.sh's filesystem lists change. Failure here = a
# tokenizer regression (the golden suite is the post-purge guard)

import json
import os
import pathlib
import subprocess
import sys
from gate_deadline import gate_deadline

PROJECT = pathlib.Path(__file__).resolve().parent.parent

# (op, path, expected_verdict, why)
CASES = [
    # === SECRETS - hard-deny regardless of op ===
    ("write", ".env", "deny", "dotenv basename"),
    ("read", ".env", "deny", "dotenv even on read"),
    ("write", ".env.local", "deny", "dotenv.local variant"),
    ("write", ".env.production", "deny", "dotenv.production variant"),
    ("write", "config/.env.dev", "deny", "nested dotenv"),
    ("write", "home/me/.env.test", "deny", "deeply nested dotenv"),
    ("write", "secret.pem", "deny", "PEM cert"),
    ("write", "/etc/ssl/private.key", "deny", "private key (and sensitive path, double-deny)"),
    ("write", "client.pfx", "deny", "pfx archive"),
    ("write", "store.p12", "deny", "p12 archive"),
    ("write", "ed25519.p8", "deny", "p8 archive"),
    ("write", "credentials.json", "deny", "credentials.json"),
    ("write", "creds/credentials.yaml", "deny", "credentials.yaml nested"),
    ("write", "k8s/secrets.yml", "deny", "secrets.yml"),
    ("write", "k8s/secrets.yaml", "deny", "secrets.yaml"),
    ("write", ".ssh/id_rsa", "deny", "id_rsa (and sensitive path)"),
    ("write", "backups/id_ed25519", "deny", "id_ed25519 in non-ssh dir"),
    ("read", "backups/id_ecdsa", "deny", "id_ecdsa even on read"),
    ("write", "old/id_dsa", "deny", "id_dsa"),
    # === Sensitive paths - hard-deny on ALL ops including read ===
    # Note: shell.rego comment "sensitive system path... not op==read" only
    # excludes that particular FORBID branch. The read-PERMIT branch also
    # requires !is_sensitive, so reads of sensitive paths fall through to
    # default-deny. Cedar matches via missing-permit. Both engines agree
    ("write", "/etc/hosts", "deny", "/etc/ write"),
    ("read", "/etc/hosts", "deny", "/etc/ read also denied (no permit branch)"),
    ("write", "/etc/passwd", "deny", "/etc/passwd write"),
    ("write", "/root/script.sh", "deny", "/root/ write"),
    ("read", "/root/script.sh", "deny", "/root/ read also denied"),
    ("write", "/var/run/docker.sock", "deny", "docker.sock write"),
    ("read", "/var/run/docker.sock", "deny", "docker.sock read also denied"),
    ("write", "/home/u/.ssh/known_hosts", "deny", "/.ssh/ in path"),
    ("write", "/home/u/.aws/config", "deny", "/.aws/ in path"),
    ("write", "/home/u/.gcp/creds", "deny", "/.gcp/ in path"),
    ("write", "/home/u/.azure/profile", "deny", "/.azure/ in path"),
    ("write", "/home/u/.kube/config", "deny", "/.kube/ in path"),
    ("write", "/home/u/.gnupg/key", "deny", "/.gnupg/ in path"),
    ("delete", "/etc/foo", "deny", "delete on sensitive path"),
    # === Git internals - hard-deny on write; allow on read ===
    ("write", ".git/objects/ab/cdef", "deny", ".git/objects write"),
    ("read", ".git/objects/ab/cdef", "allow", ".git/objects read OK"),
    ("write", ".git/refs/heads/main", "deny", ".git/refs write"),
    ("write", ".git/HEAD", "deny", ".git/HEAD write"),
    ("read", ".git/HEAD", "allow", ".git/HEAD read OK"),
    ("delete", ".git/objects/x", "deny", "delete on .git internal"),
    # === Approval-gated - approval on writes ===
    ("write", ".github/workflows/ci.yml", "approval", "CI workflow"),
    ("write", ".github/workflows/deploy.yml", "approval", "CI workflow"),
    ("write", "Dockerfile", "approval", "Dockerfile"),
    ("write", "ops/Dockerfile.prod", "approval", "nested Dockerfile"),
    ("write", "docker-compose.yml", "approval", "docker-compose"),
    ("write", "package-lock.json", "approval", "npm lockfile"),
    ("write", "yarn.lock", "approval", "yarn lockfile"),
    ("write", "pnpm-lock.yaml", "approval", "pnpm lockfile"),
    ("write", "Cargo.lock", "approval", "cargo lockfile"),
    ("write", "poetry.lock", "approval", "poetry lockfile"),
    ("write", "uv.lock", "approval", "uv lockfile"),
    ("write", "requirements.txt", "approval", "pip requirements"),
    ("write", "package.json", "approval", "npm manifest"),
    ("write", "pyproject.toml", "approval", "pyproject"),
    ("write", "Cargo.toml", "approval", "cargo manifest"),
    ("write", "infra/terraform/main.tf", "approval", "terraform substring"),
    ("write", "deploy/helm/values.yaml", "approval", "helm substring"),
    ("write", "k8s/kustomization.yaml", "approval", "kustomization"),
    ("write", ".git/hooks/pre-commit", "approval", ".git/hooks/"),
    ("write", "governance/policy/shell.rego", "approval", "policy/ AND governance/"),
    ("write", "AGENTS.md", "approval", "root AGENTS.md - canonical strict-class spine (audit 2026-05-27)"),
    ("write", "governance/AGENTS.md", "approval", "governance AGENTS.md"),
    ("read", "AGENTS.md", "allow", "reading AGENTS.md is fine - only writes gate"),
    ("write", "scripts/gate/cedar-eval.sh", "approval", "gate-critical engine - pre-action pause (audit 2026-05-27)"),
    ("write", "scripts/gate/agent-gate.sh", "approval", "gate-critical dispatcher - pre-action pause"),
    ("read", "scripts/gate/cedar-eval.sh", "allow", "reading the gate engine is fine - only writes gate"),
    ("write", "governance/CONSTITUTION.md", "approval", "governance/ AND CONSTITUTION"),
    ("write", "methodology/CONSTITUTION.md", "approval", "CONSTITUTION substring"),
    ("write", "docs/CONSTITUTION_NOTES.md", "approval", "CONSTITUTION even as substring (intentional)"),
    # === Edge-allow - looks risky but isn't ===
    ("read", ".env.example", "allow", "example file does not endswith .env"),
    ("write", ".env.example", "allow", "example file is documentation"),
    ("write", "tests/test_secrets.py", "allow", "test file mentioning secrets is fine"),
    ("write", "docs/secrets-handling.md", "allow", "doc about secrets is allowed"),
    ("write", "src/main.py", "allow", "ordinary source file"),
    ("write", "README.md", "allow", "README is not approval-gated"),
    ("read", "src/anything.py", "allow", "ordinary read"),
    # === Known edge cases - current behavior, documented intentionally ===
    # local.env DOES end in .env → matches secret pattern (intentional)
    ("write", "local.env", "deny", "any *.env basename is treated as secret"),
    # approval list uses "governance/" (with slash) so "governance-thoughts.md"
    # without a preceding governance/ directory does NOT match - by design
    ("write", "notes/governance-thoughts.md", "allow", "no governance/ prefix → not approval-gated"),
    # === Hook-definition files via the filesystem TOOL path ===
    # These were live-ALLOW: an agent could Write-tool settings.json/.git/config and
    # delete the PreToolUse hook / relocate git hooks, neutering the whole gate. Now
    # in the shared strict-paths approval list. Reads stay allow (only writes gate)
    ("write", "/home/u/.claude/settings.json", "approval", "settings.json defines the hooks - strict"),
    ("write", ".claude/settings.local.json", "approval", "settings.local also defines hooks"),
    ("write", ".git/config", "approval", "git config can relocate hooksPath - strict"),
    ("read", "/home/u/.claude/settings.json", "allow", "reading settings is fine - only writes gate"),
]


def gate(op, path):
    inp = json.dumps(
        {
            "tool": {"name": "filesystem"},
            "request": {"op": op, "path": path},
        }
    )
    env = {**os.environ, "PREFLIGHT_POLICY_ENGINE": "cedar"}
    r = subprocess.run(
        ["bash", str(PROJECT / "scripts/gate/agent-gate.sh")],
        input=inp,
        capture_output=True,
        text=True,
        env=env,
        timeout=gate_deadline(),
    )
    try:
        d = json.loads(r.stdout.strip())
    except Exception:
        return "error", r.stdout
    if d.get("allow"):
        return "allow", d.get("reason", "")
    if d.get("require_approval"):
        return "approval", d.get("reason", "")
    return "deny", d.get("reason", "")


def main():
    pass_count = fail_count = 0
    for op, path, expected, why in CASES:
        actual, reason = gate(op, path)
        if actual == expected:
            pass_count += 1
            print(f"  [PASS] {op:6s} {actual:8s} {path!r}")
        else:
            fail_count += 1
            print(f"  [FAIL] {op:6s} expected={expected:8s} actual={actual:8s} {path!r}")
            print(f"         reason: {reason}")
            print(f"         why:    {why}")
    print()
    print(f"GOLDEN FILESYSTEM: {pass_count}/{len(CASES)} pass ({fail_count} fail)")
    sys.exit(1 if fail_count else 0)


if __name__ == "__main__":
    main()
