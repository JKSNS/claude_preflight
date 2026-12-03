# templates/

Scaffolding copied into an adopting project by `scripts/governance/governance-init.sh`. These are starting
points written in one project's voice, not doctrine to adopt verbatim.

## Why it exists

A governance layer is worthless if every project has to invent its own rules from nothing. This
folder gives a new project a complete, working set of doctrine documents, memory structure and
config on day one, so the work becomes editing rather than authoring.

The opposite failure is adopting rules you never agreed to. `governance-check.sh` treats
doctrine drafted from session memory as a hard failure for exactly that reason. Run
`scripts/governance/project-ingest.sh`, answer the onboarding questions, then rewrite these against your
own project.

## Layout

| Path | What it is | Needed? |
|---|---|---|
| `CONSTITUTION.md` | Rule-of-law template: what an agent may and may not do | Yes, rewrite it |
| `AGENTS.md` | Day-to-day rules of engagement | Yes, rewrite it |
| `GOVERNANCE.md`, `INTERACTION_STANDARDS.md`, `PROJECT_MEMORY_CONTRACT.md` | Supporting doctrine | Optional |
| `ANTI_PATTERNS.md` | Catalogue of failure modes, including banned marketing vocabulary | Optional |
| `policy-map.md` | Ties every MUST or NEVER to the thing that enforces it | Yes, for enforceable rules |
| `PROMOTION_QUEUE.md`, `OPERATOR_QUEUE.md` | Working queues, seeded empty | Optional |
| `COMPLETED.md`, `MILESTONES.md`, `SESSION_LOG.md` | Working-record stubs | Optional |
| `SOUL.md.template` | Selects an agent voice from `personas/` | No. Pure preference |
| `.agent/` | YAML config: tiers, review gates, audit agents | Yes |
| `docs/` | Document stubs for a new project | Optional |
| `memory/` | The memory lifecycle skeleton | Yes, if you use memory promotion |
| `methodology-tree/` | A standalone constitution tree, forkable on its own | Optional |
| `audits/playbooks/` | Audit and multi-lens council prompts | Optional |
| `personas/` | Eight tone presets | No. Pure preference |
| `adapters/` | Policy-gate glue for opencode and Hermes | Only for those runtimes |

## The opinionated parts

Some of this is taste rather than technical need. Each has a clean removal path:

| Piece | To remove |
|---|---|
| `personas/` and `SOUL.md.template` | Delete both. The agent uses its default voice |
| The six-field Continuation Contract in `AGENTS.md` | Delete the section and the Stop hook enforcing it |
| Council capture triggers in `CONSTITUTION.md` | Drop those sections. The scripts stay callable on demand |
| Tier default in `.agent/project-tier.yaml` | Ships as tier 1. Set your own, or tier 0 for a minimal file set |

## Do you need this folder?

Only if you scaffold new projects. `governance-init.sh` has nothing to copy without it. Projects
already scaffolded work from their own copies and are unaffected if you delete it in a fork.
