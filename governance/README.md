# governance/

The policy-and-doctrine half of the bundle: the Cedar policies that block agent actions, the
document templates copied into adopting projects, and a few notes on what each part is worth
and how to port it.

## Why it exists

An agent that only reads rules as prose drifts. Prose is advisory, it is forgotten across
compaction, and a model can reason its way around it. So rules here exist in two forms and
the folder keeps them tied together:

- **Executable** - `policy/cedar/*.cedar`, evaluated on every tool call by the PreToolUse
  hook through `scripts/gate/agent-gate.sh`. Returns allow, require_approval, or deny.
- **Prose** - `templates/`, read by the agent at session start.

The tie is `templates/policy-map.md`: every MUST or NEVER in a project's doctrine needs a
row naming what enforces it, or an explicit human waiver. `scripts/governance/governance-check.sh`
fails the project when a rule has no executable backing. A rule that lives only in prose is
the failure mode this folder exists to prevent.

How to *run* the layer (install, memory promotion, council, adversarial audit) is not
documented here: see `docs/COMMANDS.md`, `docs/ARCHITECTURE.md`, and `skills/govern/SKILL.md`.

## Layout

| Path | What it is |
|---|---|
| `policy/cedar/` | The live policy bundle. 9 per-class sources (shell, filesystem, network, secrets, dependencies, git, deployment, upstream, review) concatenated into `agent.cedar`, plus schemas and an empty entity store. Cedar has no regex by design, so pattern matching lives in `scripts/gate/cedar-eval.sh`; `policy/cedar/TOKEN_CONTRACT.md` documents every flag that tokenizer computes. |
| `templates/` | Scaffolding copied into a target project by `scripts/governance/governance-init.sh`. Doctrine docs, the `memory/` lifecycle skeleton, `methodology-tree/`, `.agent/*.yaml` config, audit and council playbooks, `docs/` stubs, and runtime adapters (`adapters/`, `devcontainer/`). |
| `onboarding/questions.md` | The 20-question intake bank used by `scripts/governance/govern-onboard.sh` to fill a new project's doctrine. Each question names the doc that absorbs the answer. |
| `VALUE_ADD_MAP.md` | Per-primitive record of which parts are measured, which are only smoke-tested, and how to turn each one off. |
| `PORTABILITY_MAP.md` | What is Claude Code specific versus agent-agnostic, for porting to another runtime. |
| `METHODOLOGY_STANDALONE.md` | How to fork `templates/methodology-tree/` on its own, without the rest of the bundle. |

## policy/cedar/ is strict-class

Editing a `.cedar` file changes what the agent is allowed to do, so it is gated: an agent
may stage a proposed change (`scripts/governance/ratify-queue.sh stage`) but a human applies it via
`/preflight --ratify`. No self-approval, and a council does not substitute for the human.
`tests/golden_shell.py` and `tests/golden_filesystem.py` pin the verdicts and are the
regression guard.

## templates/CONSTITUTION.md and templates/AGENTS.md are starting points, not doctrine

They are written in one project's voice and encode that project's opinions. Adopting them
verbatim hands you rules you never agreed to. They are meant to be rewritten against your
project: run `scripts/governance/project-ingest.sh`, answer the onboarding questions, then draft.
`governance-check.sh` treats doctrine drafted from session memory as a hard failure for
exactly this reason.

That goes double for the parts that are personal taste rather than technical need:

| Opinionated piece | How to remove or invert |
|---|---|
| `templates/personas/` and `SOUL.md.template` (7 agent voices, one of which caps sentences at five words) | Delete the directory. With no `SOUL.md`, the agent uses default behavior. |
| The six-field Continuation Contract in `templates/AGENTS.md` | Delete the section and the Stop hook that enforces it. Nothing else depends on it. |
| Council and idea-log capture triggers | Drop those sections from the constitution. The scripts stay callable on demand. |
| Tier default in `templates/.agent/project-tier.yaml` (ships as tier 1) | Set your own tier, or install at tier 0 for the minimal file set. |

## Do you need this folder?

If you are adopting the bundle: yes for `policy/cedar/` and `templates/`. `agent-gate.sh`
evaluates against the Cedar files, so deleting them leaves the PreToolUse hook with nothing
to enforce and `tests/cedar_live.py` fails. Deleting `templates/` leaves
`governance-init.sh` with nothing to copy into new projects, though projects already
scaffolded keep working from their own copies.

Everything else is reading, not machinery. `VALUE_ADD_MAP.md`, `PORTABILITY_MAP.md` and
`METHODOLOGY_STANDALONE.md` help you decide what to keep and how to port it. Delete them in a
fork and nothing breaks.

## Caveats

- `policy/cedar/README.md` and `TOKEN_CONTRACT.md` carry legacy wording naming a superseded
  engine as the source of truth for the pattern lists. It was purged in ADR 0006 and Cedar is
  now the sole engine. The live source of truth is `scripts/gate/cedar-eval.sh` plus the golden
  suites. Their tables remain accurate about what each flag means.
- Nothing owns decommissioning yet: no artifact, gate or ritual notices that a script, policy
  or hook is dead and removes it with its references.
- Only the policy gate has measured evidence behind it. `VALUE_ADD_MAP.md` says plainly
  which primitives remain unvalidated. Do not read the doctrine templates as proven.
