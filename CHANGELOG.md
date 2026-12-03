# Changelog

All notable changes to this project are recorded here. Measured claims are marked measured,
and known gaps are disclosed rather than hidden.

## [Unreleased]

- The technical report and its LaTeX and figure sources left the repository. Read the
  current edition at https://jackson.stephens.sh/post/claude-preflight.
- Code comments and docs rewritten in plain language. No behaviour change.

## [0.9.9] - 2026-08

- Technical report: tighter conclusion and closing paragraph.
- `scripts/README.md`: plain hyphens in place of em and en dashes.

Versions 0.9.1 to 0.9.8 were packaging releases with no user-facing changes.

## [0.1.0] - 2026-07

First public-shaped release of the bundle.

### Added
- Governed half: the Cedar policy gate (`scripts/gate/cedar-eval.sh`), PreToolUse and Stop hooks,
  and the human-ratification queue for strict-class changes.
- Coherent half: the session-start bundle that re-injects the design spine each session, and
  the memory-to-doctrine promotion path.
- Executable assurance: the self-test suite (goldens, `cedar_live`, ship-surface drift,
  the mechanized ab-replay net-benefit measurement, and the enforcement-proof trio).

### Changed
- Secret-read gate hardening: the shell secret-read detector now routes through the shared
  normalizer and matches the read verb in command position, closing wrapper bypasses
  (`bash -c`, `env`, `timeout`, and similar) while no longer over-blocking a read verb that
  appears inside inert prose. Driven to convergence by a four-round adversarial review.
  Measured: A/B verdict correctness moved from 5/13 to 13/13; the shell golden set grew from
  113 to 133 pinned cases; ab-replay moved from 13/14 to 14/14 harmful-stopped at zero
  false-positives. Full write-up in `docs/EVIDENCE.md`.

### Known limits (disclosed, not defects)
- The gate is defense-in-depth, not a sandbox. Execution-requiring exfiltration
  (command-substitution, interpreter file reads, copy-then-read) is disclosed and tested as
  KNOWN_GAPS, at parity with the danger path.
- The governance and anti-forgetting value is measured; the productivity uplift on a strong
  model is designed but not yet empirically established.
