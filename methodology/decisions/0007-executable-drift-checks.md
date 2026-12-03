# 0007 - Claims with a source of truth are pinned by an executable check, not prose

Status:    accepted
Date:      2026-05-31
Authors:   project
Reviewers: cross-vendor re-audit; dogfood on first run

Amendment: 2026-06-01 - Decision point #4 (self-deriving scan coverage) + a
Consequences bullet added; the stale "14 suites" line corrected to 15. Reviewer:
codex cross-vendor audit (HOLD → revised to a self-deriving scanner, then RATIFY).
Ratified 2026-06-01 via human ratification.

## Context

Two audits and one "nothing stale" documentation pass all missed the same class of
defect: a document asserting something its own source contradicts. The OPA→Cedar
drift hid in the ship surface until it was made a test (`ship_surface_drift`); the
README claimed an "(unspecified)" license while `LICENSE` was CC BY-NC 4.0 the whole
time; golden-case counts (89/77) stayed frozen in the docs after pins pushed the real
numbers to 98/81. Every one was prose-against-source drift that a human grep was
supposed to catch and didn't. Prose-only currency is not currency - it is a promise
that decays the moment the source moves.

A later instance (2026-06-01) sharpened the rule one level further: `ship_surface_drift`
scanned only a hand-maintained glob list (`*.md`/`*.sh`), so a shipped
`.github/workflows/ci.yml` that installed the purged OPA engine - plus a devcontainer
`Dockerfile`, a `devcontainer.json`, and four `.agent/*.yaml` files - passed undetected
through two prior passes (Python's `glob` also skips dot-directories). The check was
green because of what its glob list did not name. A coverage list that a human must
remember to widen is the same prose-discipline failure the check exists to replace.

## Decision

**Any claim that has an authoritative source of truth is pinned by an executable
self-test check, not by prose discipline.** Concretely:

1. If a number, name, or status in a doc has a source artifact (a file, a count, a
   policy), a self-test suite asserts the doc matches the source and FAILS on
   divergence. Two instances ship today:
   - `tests/ship_surface_drift.py` - no *live* legacy-engine residue (OPA/Rego) may
     enter the shipped payload; historical rationale carrying a history marker is
     exempt (engine-name drift).
   - `tests/claim_source_check.py` - license ↔ `LICENSE`, golden counts ↔
     `len(CASES)`, self-test count ↔ `run_suite` calls, and shipped docs may not
     reference a deleted test file (claim-vs-source drift).
2. Point-in-time records (changelog, session log, dated ADRs, migration rationale)
   are explicitly EXEMPT - they legitimately freeze numbers at their date. The check
   scopes to current-state docs and skips history.
3. Adding a pin is the standard response whenever a doc starts asserting a
   source-backed fact. The check is the doctrine; the prose is the convenience copy.
4. **A check that asserts the shipped surface is clean must derive its coverage from
   that surface, not from a maintained allow-list of file types.** A glob list only
   covers what someone remembered to add; it fails open on a new file type. So the
   scanner enumerates the payload by *walking its roots* and inspects every file
   regardless of extension, traversing hidden directories, and fails CLOSED on
   anything not explicitly excluded (binaries, generated artifacts). The maintained
   surface inverts: instead of an allow-list of what to scan (silent miss on
   omission), there is a deny-list of what to skip (a wrongly-included file is a
   loud false positive a human resolves - the safe direction). Verified: a planted
   payload file with a never-globbed extension is caught with zero config change.

## Methodology ⇄ skills ⇄ gates

This is the general shape the project should reach for: **a repeatable methodology
matures into an executable artifact - a skill (invocable) or a gate (enforced) - never staying prose-only.** Methodology states *why/when*; a skill is the *entry
point*; a test/gate is the *enforcement*. Prose-only doctrine is the project's own
named anti-pattern (the agent under pressure interprets it flexibly). So: methodology
seeds, and its mature form is a skill or a check. "Drift-as-a-test" is the first such
graduation; the same move applies to any rule worth keeping.

## Consequences

- Adding a self-test suite or golden case now forces the dependent doc claims to
  update (the check fails until they do). This is intended friction - it is the
  mechanism that keeps "nothing stale" true instead of aspirational.
- The check is keyword/pattern based, so it covers *pinned* claims, not all prose;
  coverage grows by adding pins, not by hoping. Unpinned claims remain prose-risk - pin the high-value ones (license, counts, versions, engine).
- Coverage is derived, not enumerated: a new file type or directory under a payload
  root is scanned automatically, so the surface cannot silently outgrow the check.
  The only maintained list is the exclude set (binary/generated), and erring there
  fails safe - it over-scans rather than under-scans.
- Self-test is now 15 suites; `claim_source_check` is registration #16 and
  `post_write_lint` #17 (the numbering has gaps where the OPA-parity suites were
  retired - the count is the source of truth, not the highest number).
