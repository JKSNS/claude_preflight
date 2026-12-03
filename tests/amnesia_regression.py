#!/usr/bin/env python3
# Amnesia regression test for the session-start methodology-genome bundle
#
# Verifies that a fresh agent session loaded with ONLY the bundle can recover
# the correct project posture - same first-action, same constraints, same
# awareness of in-flight work as the pre-compaction session would have had
#
# This is the compaction-as-INJECTION test: if the post-compact agent is
# duller than pre-compact, the bundle has failed
#
# v0 approach: structural assertions on the compiled bundle. The bundle
# Must contain machine-detectable evidence of:
#   1. Mission statement (load-bearing rules)
#   2. Open audit findings (if any)
#   3. Last shipped work (COMPLETED head)
#   4. Active in-flight work (WORKING_ON head, if file exists)
#   5. Memory index (constraints the agent must respect)
#   6. Next-action decision tree (top-down guidance)
#   7. Pair-with-codex how-to (working invocation; not stale form)
#   8. R/A/K checklist
#
# Future v1: spawn a clean Claude session with only the bundle, ask it
# "what's the highest-priority task?" and compare to the live answer
# That needs live Claude API sessions, so it's out of scope for v0
import pathlib
import re
import subprocess
import sys
from gate_deadline import gate_deadline

PROJECT = pathlib.Path(__file__).resolve().parent.parent
BUNDLE_CMD = [str(PROJECT / "scripts/session/compile-session-start.sh")]


def compile_bundle():
    r = subprocess.run(BUNDLE_CMD, capture_output=True, text=True, timeout=gate_deadline())
    if r.returncode != 0:
        print(f"  [FAIL] compile-session-start.sh exit {r.returncode}")
        print(r.stderr[:500])
        sys.exit(2)
    return r.stdout


def _spine_1b_faithful(bundle):
    # True iff Section 1b re-injected the body of the architecture spine
    #
    # Guards the anti-forgetting invariant that compile-session-start.sh:108
    # (`head -n 60` of the spine) lands in the bundle. Three layers, because a marker
    # and a length floor alone can't prove the body is the real, current spine:
    # (1) the section + a stable anchor are present;
    # (2) the body clears a non-trivial length floor; (3) source fidelity - >=80% of
    # the spine file's first 60 non-blank lines appear verbatim in the injected body,
    # so stale or unrelated 2KB of text containing the anchor can't pass
    if "## 1b. Architecture" not in bundle:
        return False
    body = bundle.split("## 1b. Architecture", 1)[-1].split("## 2. Doctrine", 1)[0]
    # Anchor lives at docs/ARCHITECTURE.md:17 - inside the head -n 60 window. Floor
    # (2,000) sits well below the live body (~2,900) so ordinary spine trims stay green
    if "## System at a glance" not in body or len(body) < 2_000:
        return False
    spine = None
    for rel in ("docs/ARCHITECTURE.md", "ARCHITECTURE.md"):
        p = PROJECT / rel
        if p.is_file():
            spine = p.read_text(errors="replace")
            break
    if spine is None:
        return False
    src = [ln.strip() for ln in spine.splitlines()[:60] if ln.strip()]
    if not src:
        return False
    hit = sum(1 for ln in src if ln in body)
    return hit >= 0.8 * len(src)


# Each check: (name, predicate_lambda, why-this-matters)
CHECKS = [
    ("contains mission header",
     lambda b: re.search(r"^## 1\. Mission", b, re.M) is not None,
     "agent must know what the project is"),
    ("contains doctrine bullets (≥6)",
     lambda b: len(re.findall(r"^- \*\*", b, re.M)) >= 6,
     "binding rules must be enumerated"),
    ("references compaction-as-injection",
     lambda b: "compaction-as-INJECTION" in b.lower() or "compaction-as-injection" in b.lower(),
     "the load-bearing principle must be in every bundle"),
    ("references continuation contract",
     lambda b: "continuation contract" in b.lower(),
     "completion protocol must be top-of-mind"),
    ("contains engineering-default invocation triggers section",
     lambda b: "## 2b. Engineering defaults" in b
               and "META-TRIGGER" in b
               and "invariant being protected" in b,
     "Codex 2026-05-16 meta-trigger + invocation triggers must inject every session"),
    ("contains at least 10 specific triggers",
     lambda b: len(re.findall(r"^- \*\*", b, re.M)) >= 10,
     "triggers are bullet-format; missing means section gutted"),
    ("contains active-state table",
     lambda b: "## 3. Active state" in b and "| Signal | Value |" in b,
     "agent must see current counts (audits, completed, memory)"),
    ("active-state count is single digit per cell (not '0\\n0')",
     lambda b: not re.search(r"\|\s*0\n0", b) and not re.search(r"\|\s*\d+\n\d+\s*\|", b),
     "count-function bug regression guard"),
    ("contains last-5-completed receipts",
     lambda b: "### Last 5 COMPLETED.md receipts" in b,
     "agent must see what just shipped"),
    # A freshly-cloned project has no auto-memory yet, so requiring `feedback_` content
    # outright made this pin unpassable for every new adopter - self-test read 20/21 on a
    # fresh clone while three docs advertised 21/21 (2026-08-02 audit). The guard that
    # matters is that the section is never SILENTLY empty: either rules are embedded, or the
    # bundle says in so many words that none were loaded
    ("contains memory-index section (MEMORY.md embedded, or absence stated explicitly)",
     lambda b: "## 4. Constraints" in b and ("feedback_" in b or "Section 4 is EMPTY" in b),
     "memory index must be loaded so agent knows applicable rules - or say it is empty"),
    ("contains next-action decision tree",
     lambda b: "## 6. Next-action decision tree" in b and re.search(r"^1\.\s+\*\*If", b, re.M) is not None,
     "first action must be derivable from the bundle alone"),
    ("references active milestones (Section 3b or NONE marker)",
     lambda b: "Active milestones" in b,
     "milestone framework must be visible to every post-compact session"),
    ("decision tree references milestone priority",
     lambda b: re.search(r"milestone", b, re.I) is not None and "Active milestone" in b,
     "Section 6 step 2 must direct work toward the active milestone"),
    ("SOUL.md persona surfaces when present (Section 0)",
     lambda b: (not pathlib.Path(PROJECT / "SOUL.md").is_file())
               or "ACTIVE PERSONA:" in b,
     "if SOUL.md is set, Section 0 must mark ACTIVE PERSONA so the persona is visible (codex 2026-05-17 trap fix)"),
    ("/preflight SKILL.md has interactive-walkthrough section",
     lambda b: (PROJECT / "SKILL.md").is_file()
               and "Bare `/preflight` - interactive walkthrough" in (PROJECT / "SKILL.md").read_text()
               and "Per-feature flags" in (PROJECT / "SKILL.md").read_text(),
     "SKILL.md must keep the onboarding walkthrough + per-feature flags sections (2026-05-17 consolidation)"),
    ("contains R/A/K checklist",
     lambda b: re.search(r"R\s*\(Rules\)", b) and re.search(r"A\s*\(Architecture\)", b),
     "R/A/K is the cold-start expansion protocol"),
    ("Section 1b re-injects the architecture spine BODY (source-faithful)",
     _spine_1b_faithful,
     "anti-forgetting: the spine head -n 60 (compile-session-start.sh:108) must actually land in the bundle. "
     "The R/A/K check above only matches the Section-7 'A (Architecture)' label, never the spine BODY - so the "
     "spine could empty and the suite stay green. Closes that mechanized-but-untested gap (codex + council 2026-06-08)."),
    ("contains pair-with-codex how-to with CORRECT invocation",
     lambda b: "cat <file" in b and "codex exec -" in b,
     "stale --quiet invocation would silently fail; current invocation must be in the bundle"),
    ("excludes stale invocation forms (or marks them as DON'T)",
     lambda b: ("codex review --quiet" not in b
                or all("NOT" in b[max(0, m.start()-20):m.start()]
                       for m in re.finditer(r"codex review --quiet", b))),
     "stale forms would cause failure if cargo-culted; bundle may show them only as negative examples"),
    ("contains provenance section",
     lambda b: "## 9. Provenance" in b,
     "agent should know where each section came from"),
    ("under 15K-token budget (~60KB)",
     lambda b: len(b) < 60_000,
     "hard cap per design goal - anti-token-bloat"),
    ("over 3K-bytes minimum (not a stub)",
     lambda b: len(b) > 3_000,
     "if bundle shrinks unexpectedly, something is broken"),
]


def main():
    bundle = compile_bundle()
    pass_n = fail_n = 0
    for name, pred, why in CHECKS:
        try:
            ok = pred(bundle)
        except Exception as e:
            ok = False
            why = f"{why} (predicate raised: {e})"
        if ok:
            pass_n += 1
            print(f"  [PASS] {name}")
        else:
            fail_n += 1
            print(f"  [FAIL] {name}")
            print(f"         why: {why}")
    print()
    print(f"AMNESIA REGRESSION: {pass_n}/{len(CHECKS)} pass ({fail_n} fail)")
    print(f"Bundle size: {len(bundle):,} bytes (~{len(bundle)//4:,} tokens; budget 15K)")
    sys.exit(1 if fail_n else 0)


if __name__ == "__main__":
    main()
