#!/usr/bin/env python3
# claim_source_check - pins the doc claims that matter most to their source of truth
#
# `ship_surface_drift` catches engine-name drift (OPA/Rego prose), but it does NOT
# catch "a doc asserts X while the file it describes says Y" - the class that let the
# README claim an "(unspecified)" license while LICENSE was CC BY-NC 4.0 the whole
# time. This suite closes that gap: it fails when a load-bearing, source-backed claim
# in a current-state doc diverges from the artifact it refers to
#
# Scope: current-state docs only. Point-in-time records (the changelog, session log,
# dated ADRs, migration rationale) legitimately freeze numbers at their date and are
# SKIPPED. Add a pin whenever a doc starts asserting a number/name with a real source
import os, re, sys, glob

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Point-in-time records: numbers in these are frozen history, not current claims
SKIP = {"COMPLETED.md", "SESSION_LOG.md", "CHANGELOG.md",
        "blog-draft-scaffold-greater-than-model.md", "staleness-report.md"}

def rd(rel):
    p = os.path.join(ROOT, rel)
    return open(p, errors="replace").read() if os.path.exists(p) else None

def live_docs():
    out = []
    for g in ("*.md", "docs/*.md", "governance/*.md"):
        for p in glob.glob(os.path.join(ROOT, g)):
            if os.path.basename(p) not in SKIP:
                out.append(p)
    return out

violations = []
def check(ok, msg):
    if not ok:
        violations.append(msg)

# ── Pin 1: LICENSE ↔ README License section ──────────────────────────────────
lic = rd("LICENSE")
readme = rd("README.md") or ""
if lic:
    lic_name = lic.strip().splitlines()[0].strip()
    m = re.search(r"^##+\s*License\s*$(.+?)(^\Z|^##\s)", readme, re.S | re.M)
    sec = m.group(1) if m else ""
    check(bool(sec.strip()), "README has no License section, but a LICENSE file exists")
    check("unspecified" not in sec.lower() and "todo" not in sec.lower(),
          f"README License says 'unspecified'/'TODO' but LICENSE is {lic_name!r}")
    tokens = [t for t in ("Creative Commons", "CC BY-NC", "BY-NC", "NonCommercial",
                          "MIT", "Apache", "GPL", "BSD") if t.lower() in lic.lower()]
    if tokens:
        check(any(t.lower() in sec.lower() for t in tokens),
              f"README License section does not name the actual license ({lic_name!r})")
    print(f"  [pin] license: {lic_name!r}")

# ── Pin 2: golden-suite case counts ↔ doc claims ─────────────────────────────
def case_count(rel):
    src = rd(rel) or ""
    m = re.search(r"\bCASES\s*=\s*\[", src)
    if not m: return None
    body = src[m.end():]
    end = re.search(r"^\]", body, re.M)
    body = body[:end.start()] if end else body
    return len(re.findall(r"^\s*\(", body, re.M))

shell_n = case_count("tests/golden_shell.py")
fs_n = case_count("tests/golden_filesystem.py")
total = (shell_n or 0) + (fs_n or 0)
print(f"  [pin] golden_shell={shell_n} golden_filesystem={fs_n} total={total} (source of truth)")
PATTERNS = []
if shell_n is not None:
    PATTERNS += [(r"golden_shell\D{0,14}?(\d{2,3})", shell_n, "golden_shell"),
                 # \b…\b(?!-) so a standalone 2-3 digit count matches ("113 shell + 81")
                 # but an ADR id does NOT ("ADR-0008 shell-AST" no longer false-matches "008")
                 (r"\b(\d{2,3})\s+shell\b(?!-)", shell_n, "shell-count")]
if fs_n is not None:
    PATTERNS += [(r"golden_filesystem\D{0,14}?(\d{2,3})", fs_n, "golden_filesystem"),
                 (r"(\d{2,3})\s+filesystem\b", fs_n, "filesystem-count")]
if total:
    PATTERNS += [(r"(\d{2,4})\s+golden cases", total, "golden-total")]
for doc in live_docs():
    text = open(doc, errors="replace").read()
    rel = os.path.relpath(doc, ROOT)
    for pat, expected, label in PATTERNS:
        for claimed in re.findall(pat, text):
            check(int(claimed) == expected,
                  f"{rel}: {label} claim {claimed} != source {expected}")

# ── Pin 3: self-test suite count ↔ "self-test N/N" claims ────────────────────
st = rd("scripts/measure/self-test.sh") or ""
suite_n = len(re.findall(r'run_suite\s+"', st))
if suite_n:
    print(f"  [pin] self-test suites = {suite_n} (source of truth)")
    for doc in live_docs():
        text = open(doc, errors="replace").read()
        rel = os.path.relpath(doc, ROOT)
        for a, b in re.findall(r"self-test\D{0,8}?(\d{1,2})\s*/\s*(\d{1,2})", text, re.I):
            check(int(a) == suite_n and int(b) == suite_n,
                  f"{rel}: self-test {a}/{b} claim != {suite_n} suites")

# ── Pin 4: shipped docs mustn't point at deleted/retired test files ──────────
# ADR 0006 retired the OPA↔Cedar parity tests; a shipped doc that still says
# "run parity_extract" sends an adopter to a test that no longer exists. This is
# the same drift class as ci.yml calling deleted tests (caught by the expanded
# ship_surface_drift globs). Filesystem-pinned: the guard self-heals if a named
# test is ever re-added. Templates are included here (but NOT in the count pins,
# which would false-positive on illustrative numbers)
def test_file_exists(name, exts=("py", "sh")):
    return any(os.path.exists(os.path.join(ROOT, "tests", f"{name}.{e}")) for e in exts)

# bare names used in prose (ADR 0006)
RETIRED_TESTS = ["parity_extract", "live_parity"]
pin4_docs = list(live_docs())
for p in glob.glob(os.path.join(ROOT, "governance/templates/**/*.md"), recursive=True):
    if os.path.basename(p) not in SKIP:
        pin4_docs.append(p)
for doc in pin4_docs:
    text = open(doc, errors="replace").read()
    rel = os.path.relpath(doc, ROOT)
    for name, ext in re.findall(r"\btests/(\w+)\.(py|sh)\b", text):
        # real test files are lowercase snake_case; skip metasyntactic
        # placeholders like tests/X.py ("guarded by `tests/X.py`")
        if not name.islower():
            continue
        check(os.path.exists(os.path.join(ROOT, "tests", f"{name}.{ext}")),
              f"{rel}: references tests/{name}.{ext} which does not exist")
    for name in RETIRED_TESTS:
        if re.search(rf"\b{re.escape(name)}\b", text):
            check(test_file_exists(name),
                  f"{rel}: references retired test '{name}' (deleted per ADR 0006) - repoint to a live suite")
print(f"  [pin] retired-test refs guarded: {RETIRED_TESTS} (filesystem-pinned, self-healing)")

if violations:
    print(f"  [FAIL] {len(violations)} claim(s) diverge from their source of truth:")
    for v in violations:
        print(f"    - {v}")
    print("CLAIM_SOURCE_CHECK: FAIL")
    sys.exit(1)
print("CLAIM_SOURCE_CHECK: PASS - current-state doc claims match their sources")
sys.exit(0)
