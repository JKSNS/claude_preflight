# 0001 - governance-check self-skips project checks, but runs coherence on the bundle

Status:    accepted
Date:      2026-05-25
Authors:   project
Reviewers: dual-vendor where required

## Context

`scripts/governance/governance-check.sh:72-76` detects the bundle's own source tree (`governance/templates/` + `skills/govern/` + no `.agent/project-tier.yaml`) and `exit 0`s before any project check runs. The rationale was sound: the bundle is the *source* of governance, not a project that has been `governance-init`'d, so the tier/policy-map/inbox checks would fail spuriously here.

But the side effect was the dogfooding gap that motivated this record: the bundle ran *zero* design-coherence enforcement on itself. It shipped an ARCHITECTURE.md template and an ADR system to other projects while keeping neither for its own tree.

## Decision

Keep the self-skip keyed on the project tier. Carve a separate **coherence path** that runs in bundle-self mode (and in any project that opts in via the `.agent/coherence-enabled` marker). The coherence checks are graph-independent and safe to run on the bundle tree; they do not depend on a `project-tier.yaml`.

## Alternatives considered

- **Remove the self-skip entirely** - rejected: floods the bundle tree with noise from the per-project checks (missing tier file, missing policy-map, etc.) that is correctly absent here.
- **A separate `coherence-check.sh` runner** - rejected: violates consolidate-orchestration (one canonical runner). The findings/JSON pipeline already lives in `governance-check.sh`.

## Consequences

- **Positive** - the bundle enforces the discipline it sells; the self-skip no longer hides design drift.
- **Negative** - `governance-check.sh` grows; the summary path had to be refactored into a function callable from both the self-skip branch and normal flow.
- **Reversibility** - cheap (delete the coherence section and the `COHERENCE_ENABLED` guard).

## References

- Related: `governance/README.md` (Caveats)
