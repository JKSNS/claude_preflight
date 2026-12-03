# governance/templates/docs

Source templates for the five standard project documents that `governance-init.sh`
copies into a project during setup.

## Why this exists

An agent that loses context between sessions needs a fixed set of places to read
"what is this system", "what is true now", and "what are we doing next". These
templates give every project the same five filenames with the same field layout, so
the agent knows where to look without being told. Each file is a heading plus a
`## Format` block that fixes the shape of an entry; the content section is an
explicit placeholder for the project to replace.

Nothing here is used by this repo at runtime. These are the copies handed to a new
project.

## Files

| File | Scaffolded to | Holds |
|---|---|---|
| `STATUS.md` | `STATUS.md` | What is true now. Dated entries, newest at the top: what changed, what was verified, what was not, open questions, next step. |
| `PLAN.md` | `PLAN.md` | What is intended next. One block per task with goal, acceptance criteria, affected files, validation plan, risk level, status. |
| `ARCHITECTURE.md` | `docs/ARCHITECTURE.md` | The design spine. One block per component: purpose, location, dependencies, consumers, invariants. |
| `RISKS.md` | `docs/RISKS.md` | Numbered risks with category, likelihood, impact, mitigation, residual, owner, review date. |
| `THREAT_MODEL.md` | `docs/THREAT_MODEL.md` | Assets, attackers, trust boundaries, abuse cases, mitigations, out of scope. |

## Tier gating

`scripts/governance/governance-init.sh` scaffolds `STATUS.md`, `PLAN.md`, and
`docs/ARCHITECTURE.md` at every tier. `RISKS.md` and `THREAT_MODEL.md` are added
only when `.agent/project-tier.yaml` declares tier 2 or higher. Existing files are
never overwritten.

Two scripts read the results: `scripts/governance/governance-check.sh` fails when
`docs/ARCHITECTURE.md` is missing or still carries the template placeholder, and
warns when any of the five has not been touched within 60 days of the last commit
(`GOVERN_DOC_STALE_DAYS`). `scripts/lifecycle/preflight-feature.sh` scaffolds
`docs/ARCHITECTURE.md` when installing the coherence layer.

## Do adopters need this?

Delete the folder and `governance-init.sh` prints a `missing template source`
warning per file and scaffolds nothing; already-scaffolded projects are unaffected.
The architecture check in `governance-check.sh` then fails until you write
`docs/ARCHITECTURE.md` yourself.

The field schemas in each `## Format` block are a personal preference, not a
technical requirement. No parser reads them. Edit the templates to your own layout,
or drop the files you do not want and the corresponding `scaffold_doc` lines in
`scripts/governance/governance-init.sh`. The one exception is `docs/ARCHITECTURE.md`, whose
presence and non-placeholder content are asserted by `governance-check.sh`.
