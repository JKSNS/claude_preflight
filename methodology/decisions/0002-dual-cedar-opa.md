# 0002 - Dual Cedar/OPA policy dispatcher with machine-enforced parity

Status:    superseded by 0006 (2026-05-27)
Date:      2026-05-25
Authors:   project
Reviewers: dual-vendor where required

## Context

Policy enforcement must evaluate on every agent tool-call (fast, in a PreToolUse hook) and be portable to machines without heavy dependencies. OPA/Rego is mature and expressive but requires the `opa` binary; a project without it would lose enforcement entirely. The decision predated this record; the rationale lived only in conversation context, which is the evaporation failure a decision record exists to prevent.

## Decision

Run a dual-layer engine: a Cedar dispatcher as the primary fast path, with OPA as the authority/fallback. The two are held to identical verdicts by a machine-enforced parity test (`tests/parity_extract.py`, `tests/live_parity.py`). When `opa` is absent, the gate degrades to advisory rather than failing closed on safe classes.

## Alternatives considered

- **OPA-only** - rejected: hard dependency; a fresh project without `opa` installed has no enforcement.
- **Cedar-only** - rejected: discards the mature Rego policy libraries and their test tooling.

## Consequences

- **Positive** - fast per-call evaluation, portable, degrades gracefully on missing tooling.
- **Negative** - two engines that must stay in lockstep; drift risk is real and only contained because parity is machine-enforced (not by discipline).
- **Reversibility** - expensive: both engines are wired into the hook path and the test suite.

## References

- Related: `governance/policy/*.rego`, `scripts/gate/cedar-eval.sh`, `scripts/gate/agent-gate.sh`, `tests/parity_extract.py`
