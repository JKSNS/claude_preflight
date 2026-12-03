# 0006 - Cedar is the sole policy engine (Rego/OPA purged)

Status:    accepted
Date:      2026-05-27
Authors:   project
Reviewers: council + golden-suite verification with Rego removed
Supersedes: 0002 (dual Cedar/OPA dispatcher)

## Context

ADR 0002 ran a dual engine - Cedar as the fast path, OPA/Rego as authority/shadow/fallback - held to identical verdicts by a parity test. That bought a differential oracle at the cost of double-maintenance and split decision-provenance (two policy languages, two test suites, drift risk).

The decisive evidence (council inventory + the Explore pass): **runtime enforcement does not live in the `.rego`.** Cedar is ABAC-only, so the pattern matching (regex for dangerous shell, secret-name detection, path classification) was always pre-computed in `scripts/gate/cedar-eval.sh`'s Python tokenizers and fed to Cedar as booleans. OPA/Rego was a reference implementation + a parity oracle, not the thing that blocks `rm -rf /`. So collapsing to Cedar does not lose enforcement - proven below.

## Decision

Cedar is the sole engine. Purged: `governance/policy/*.rego` (10 modules), `governance/policy/data/secrets_patterns.rego`, `governance/policy/tests/*.rego` (8), and the parity tests `tests/parity_extract.py` + `tests/live_parity.py` - 21 files. Kept: `governance/policy/cedar/` (15 files).

- `scripts/gate/agent-gate.sh`: routes all gateable classes through `cedar-eval.sh`, fail-closed on empty/invalid output; non-gateable input passes through. OPA shadow + fallback branches removed; EXPLAIN now emits the cedar decision.
- `hooks/pre-tool-policy-gate.sh`: advisory-mode now keys off the **cedar** toolchain (`cedar` on PATH + `cedar-eval.sh`), not `opa`. Critical: without this, removing the opa binary would silently flip the gate to allow-all.
- `tests/golden_shell.py` (79 cases) + `tests/golden_filesystem.py` (71) are the cedar-only regression guard.

## Verification (with Rego deleted)

`golden_shell 79/79`, `golden_filesystem 71/71` - `rm -rf /`, `curl|sh`, secret-env disclosure, `.ssh`/`.env`/`policy/` writes all still denied/gated. The gate enforces with zero Rego present.

## Alternatives considered

- **Keep dual-engine (ADR 0002)** - rejected: double-maintenance + split provenance is exactly the bloat the mission warns against; the oracle's value didn't justify maintaining a second policy language.
- **Drop Cedar, keep Rego/OPA** - rejected: Cedar was already the runtime default, is leaner (no opa binary dependency, better portability), and Cedar was already the intended sole engine.

## Consequences

- **Positive** - one engine, one policy language, no opa dependency; smaller install surface; no parity drift to maintain.
- **Negative** - the machine-enforced parity **oracle** is gone: `cedar-eval.sh`'s tokenizers are now the sole source of truth, with no independent engine to catch a tokenizer bug. Mitigation: the golden suites pin expected verdicts (a tokenizer regression fails them). Also, the secret-pattern data (`data/secrets_patterns.rego`) is purged - `cedar-eval.sh`'s `secret_var_names` / `secret_patterns` lists are now canonical and must list every pattern (council flag). Adding a new secret pattern now means editing `cedar-eval.sh`, not a shared data file.
- **Reversibility** - the Rego is in git history (revert the purge commit), but re-establishing parity would mean re-authoring + re-validating; treat as effectively one-way.

## References

- Supersedes `methodology/decisions/0002-dual-cedar-opa.md`
- Council: `governance/councils/20260527T043156Z/` (enforcement-preservation finding)
- `scripts/gate/cedar-eval.sh`, `scripts/gate/agent-gate.sh`, `hooks/pre-tool-policy-gate.sh`
- Guard: `tests/golden_shell.py`, `tests/golden_filesystem.py`
