#!/usr/bin/env python3
# ship_surface_drift - executable guard against engine-drift in the DROP-IN PAYLOAD
#
# The OPA->Cedar drift (ADR 0006) hid from TWO audits because detection was manual
# (a grep someone had to remember to run), not a test. This suite makes it executable:
# it FAILS if any *live* (non-history) OPA/Rego reference appears in the ship surface - the files an adopter installs, scaffolds, or reads (installer, skills, templates,
# README, operator docs). That is the surface that propagates drift into other repos
#
# Scope is the ship surface only. History (ADRs, COMPLETED, proposals, research) and a
# small set of files whose OPA/Rego references are correct BY DESIGN (the OPA->Cedar
# migrator, the tokenizer that absorbed the rego patterns, this+the audit drift probe,
# the labeled-legacy fallback) are allowlisted with the reason. Adding OPA prose to a
# template/skill/installer trips this - which is exactly the regression we want caught
import os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# ── Self-deriving ship-surface enumeration ───────────────────────────────────
# The drop-in payload is defined by its ROOTS, not by a per-extension glob list
# We walk those roots and scan EVERY text file, every extension - so a new file
# type (a .yml, a Dockerfile, a .json, a .toml) under a payload root is caught
# automatically instead of slipping through an un-widened glob. This closes the
# 2026-06-01 blind spot at its root: a glob list only covers what someone
# remembered to add; a walk covers what's there. os.walk also
# traverses dot-directories, which glob() silently skips. Fail-closed: anything
# not explicitly excluded IS scanned, so an unrecognized payload file can't hide

# Roots whose every file ships to an adopter (full recursive walk, all extensions)
# scripts/{gate,lifecycle,session,governance,measure,graph,adapters} are the
# organized drop-in surface; scripts/extras and scripts/publish stay out of the
# installer and aren't scanned as ship surface
SHIP_TREES = [
    "skills", "governance/templates", "hooks", "scripts/adapters",
    "scripts/gate", "scripts/lifecycle", "scripts/session",
    "scripts/governance", "scripts/measure", "scripts/graph",
]
# Roots that ship only their top level - their subdirs are history / by-design
# (docs/research, governance/proposals, governance/policy). Depth-1, all extensions
SHIP_TOP = ["docs", "governance", "scripts"]
# Individual top-level payload files
SHIP_FILES = ["install.sh", "bootstrap.sh", "README.md"]

# Never part of the payload: vcs, generated graph, snapshots, vendored, caches
EXCLUDE_DIRS = {".git", "graphify-out", "archive", "experiments",
                "node_modules", "__pycache__", "extras", "publish"}
# Binary / non-prose / placeholder files - scanning them is noise, not signal
EXCLUDE_EXT = {".png", ".jpg", ".jpeg", ".gif", ".ico", ".svg", ".pdf",
               ".lock", ".pyc", ".woff", ".woff2", ".ttf", ".zip", ".gz"}

def _scannable(rel):
    if os.path.basename(rel) == ".gitkeep":
        return False
    return os.path.splitext(rel)[1].lower() not in EXCLUDE_EXT

# Files whose opa/rego references are CORRECT by design - each with the reason
# (Path is relative to repo root; matched exactly.)
ALLOWLIST = {
    "scripts/lifecycle/preflight-migrate-cedar.sh": "OPA->Cedar migrator - its subject IS OPA",
    "scripts/gate/cedar-eval.sh":              "gates writes to .rego if any exist + documents the rego->tokenizer origin",
    "scripts/governance/governance-check.sh":        "labeled-legacy OPA-test fallback branch for pre-purge adopters",
    "scripts/governance/audit-context-pack.sh":      "contains the literal drift-probe grep 'opa|rego'",
    "scripts/gate/agent-gate.sh":              "past-tense purge note in header",
    "governance/policy/cedar/README.md":  "migration-rationale record (2026-05-15 OPA->Cedar)",
    "governance/policy/cedar/TOKEN_CONTRACT.md": "documents the rego-source patterns the tokenizer absorbed",
    "tests/ship_surface_drift.py":        "this guard names opa/rego in its own docs",
    "governance/idea_log.md":             "append-only dev idea-capture log - project-instance artifact, not part of the drop-in payload",
}

# Per-line history markers - a line carrying any of these is legitimate history
HISTORY = re.compile(
    r"purg|ADR[\s-]?0006|ADR[\s-]?0002|supersed|no longer|\blegacy\b|historical|"
    r"Rego/OPA purged|OPA/Rego purged|2026-05-1[0-9]|2026-05-2[0-9]|sole engine|"
    r"from OPA to Cedar|fully purged|was removed|has since been", re.I)

LIVE = re.compile(r"\bopa\b|\bOPA\b|\bRego\b|\.rego\b")

def ship_files():
    seen = set()
    for f in SHIP_FILES:
        if os.path.isfile(os.path.join(ROOT, f)):
            seen.add(f)
    # full recursive walk
    for tree in SHIP_TREES:
        for dirpath, dirnames, filenames in os.walk(os.path.join(ROOT, tree)):
            dirnames[:] = [d for d in dirnames if d not in EXCLUDE_DIRS]
            for fn in filenames:
                rel = os.path.relpath(os.path.join(dirpath, fn), ROOT)
                if _scannable(rel):
                    seen.add(rel)
    # depth-1 only
    for top in SHIP_TOP:
        d = os.path.join(ROOT, top)
        if not os.path.isdir(d):
            continue
        for fn in os.listdir(d):
            p = os.path.join(d, fn)
            rel = os.path.relpath(p, ROOT)
            if os.path.isfile(p) and _scannable(rel):
                seen.add(rel)
    return sorted(seen)

def main():
    violations = []
    checked = 0
    for rel in ship_files():
        if rel in ALLOWLIST:
            continue
        checked += 1
        with open(os.path.join(ROOT, rel), errors="replace") as f:
            for i, line in enumerate(f, 1):
                if LIVE.search(line) and not HISTORY.search(line):
                    violations.append((rel, i, line.strip()[:100]))
    print(f"  ship-surface files checked: {checked} "
          f"({len(ALLOWLIST)} allowlisted by-design)")
    if violations:
        print(f"  [FAIL] {len(violations)} live OPA/Rego reference(s) in the ship surface:")
        for rel, i, txt in violations[:40]:
            print(f"    {rel}:{i}: {txt}")
        print("  Fix: reconcile to Cedar, or - if genuinely history - add a history")
        print("  marker to the line, or allowlist the file with a reason.")
        print(f"SHIP_SURFACE_DRIFT: {len(violations)} FAIL")
        sys.exit(1)
    print("SHIP_SURFACE_DRIFT: PASS - no live OPA/Rego drift in the drop-in payload")
    sys.exit(0)

if __name__ == "__main__":
    main()
