#!/usr/bin/env python3
# research_claim_source_check - every load-bearing claim in a research report must
# carry a source
#
# Sibling of claim_source_check.py (which pins current-state doc claims to their
# source-of-truth artifacts). This one governs the OUTPUT of a deep-research run:
# a synthesized report can only be relied on if each load-bearing claim traces
# to a fetched source. It makes "cited" enforceable, not a hope - the
# guard that lets a governed deep-research skill route THROUGH the gate (the report
# is written via the Write tool to an ordinary path) without the citations being an
# honor-system afterthought
#
# Scope (deliberately narrow, to avoid false positives on prose):
# a report opts in by containing a claims block headed `## Claims` or
# `## Claim ledger`. Inside that block ONLY, every bullet line (`- ...`) is a
# load-bearing claim and must carry a source marker:
#   • an inline URL (http(s)://...), OR
#   • a `source:` / `src:` field, OR
#   • the canonical five-field provenance tuple (AGENTS.md:139, see the pattern below)
# A claim whose source is literally `unverifiable` passes ONLY if it's explicitly
# flagged `[unverifiable]` - silent unverifiability is a violation. Reports with no
# claims block aren't deep-research outputs and are skipped
#
# Default: scan research/ and docs/research/ for *.md and validate each
# --selftest: run embedded good/bad fixtures and prove the guard accepts a cited
# report and rejects an uncited one (so the suite is meaningful even with no reports
# on disk). self-test.sh wires --selftest
import os, re, sys, glob

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

CLAIMS_HEADER = re.compile(r"^##+\s*(Claims|Claim ledger)\s*$", re.I | re.M)
URL = re.compile(r"https?://\S+")
SOURCE_FIELD = re.compile(r"\b(source|src)\s*[:=]", re.I)
# Five-field provenance tuple from AGENTS.md:139
FIVE_TUPLE = re.compile(r"source.*date.*confidence.*type.*target", re.I)


def claims_block(text):
    # Return the text of the report's claims block, or None if it has none
    m = CLAIMS_HEADER.search(text)
    if not m:
        return None
    rest = text[m.end():]
    # block ends at the next H2
    nxt = re.search(r"^##\s", rest, re.M)
    return rest[: nxt.start()] if nxt else rest


def validate_report(text, label="report"):
    # Return a list of provenance violations for one report (empty == clean)
    block = claims_block(text)
    if block is None:
        # not a research report; nothing to govern
        return []
    out = []
    for raw in block.splitlines():
        line = raw.strip()
        if not line.startswith("- "):
            continue
        claim = line[2:].strip()
        if not claim:
            continue
        if "unverifiable" in claim.lower():
            if "[unverifiable]" not in claim.lower():
                out.append(f"{label}: claim flagged unverifiable without an explicit "
                           f"[unverifiable] marker - {claim[:70]!r}")
            continue
        if URL.search(claim) or SOURCE_FIELD.search(claim) or FIVE_TUPLE.search(claim):
            continue
        out.append(f"{label}: load-bearing claim with no source (URL / source: / 5-tuple) "
                   f" - {claim[:70]!r}")
    return out


# ── Embedded fixtures: prove the guard accepts cited + rejects uncited ──────────
_GOOD = """# Research: widget latency
## Claims
- p99 latency regressed 40% after v2.3  source: https://status.example/incident/42
- the cause was a missing index  (source: https://github.com/x/y/pull/9)
- vendor confirmed a fix is shipping Q3 [unverifiable] source: unverifiable (vendor call, no link)
"""
_BAD = """# Research: widget latency
## Claims
- p99 latency regressed 40% after v2.3
- the cause was probably a missing index
"""


def selftest():
    good = validate_report(_GOOD, "good-fixture")
    bad = validate_report(_BAD, "bad-fixture")
    ok = True
    if good:
        ok = False
        print(f"  [FAIL] cited fixture flagged {len(good)} false violation(s): {good}")
    else:
        print("  [pass] cited fixture: 0 violations")
    if len(bad) >= 2:
        print(f"  [pass] uncited fixture: {len(bad)} violations caught (expected >=2)")
    else:
        ok = False
        print(f"  [FAIL] uncited fixture: only {len(bad)} violation(s) caught, expected >=2")
    if ok:
        print("RESEARCH_CLAIM_SOURCE_CHECK: PASS (selftest - guard accepts cited, rejects uncited)")
        return 0
    print("RESEARCH_CLAIM_SOURCE_CHECK: FAIL (selftest - guard is not load-bearing)")
    return 1


def scan():
    reports = []
    for g in ("research/*.md", "docs/research/*.md"):
        reports.extend(glob.glob(os.path.join(ROOT, g)))
    violations = []
    checked = 0
    for p in reports:
        text = open(p, errors="replace").read()
        if claims_block(text) is None:
            continue
        checked += 1
        violations.extend(validate_report(text, os.path.relpath(p, ROOT)))
    if violations:
        print(f"  [FAIL] {len(violations)} research claim(s) lack provenance:")
        for v in violations:
            print(f"    - {v}")
        print("RESEARCH_CLAIM_SOURCE_CHECK: FAIL")
        return 1
    print(f"RESEARCH_CLAIM_SOURCE_CHECK: PASS ({checked} report(s) checked, all claims sourced)")
    return 0


if __name__ == "__main__":
    sys.exit(selftest() if "--selftest" in sys.argv else scan())
