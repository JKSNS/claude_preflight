# SKILLS

Slash skills available in Claude Code once preflight is installed. Each skill has a trigger phrase and a specific job.

For raw commands (shell scripts, etc.) see [`COMMANDS.md`](COMMANDS.md). For when each skill should fire see [`PROJECT-MAINTENANCE.md`](PROJECT-MAINTENANCE.md).

## `/preflight`

**Trigger**: `/preflight`, `/preflight --<feature>`, or per-feature flags.

**Purpose**: Interactive opt-in onboarding for every feature this bundle ships.

| Form | What it does |
|---|---|
| `/preflight` (bare) | 5-feature walkthrough: env-detect → per-feature yes/no → summary. Files only copied on "yes". |
| `/preflight --ollama` | Re-pick Ollama model graphify uses |
| `/preflight --graph` | Build/rebuild knowledge graph |
| `/preflight --goal` | Install/remove goal milestones |
| `/preflight --soul` | Install/remove SOUL personas |
| `/preflight --council` | Toggle council-suggest rule in AGENTS.md |
| `/preflight --status` | Show install state for every feature |
| `/preflight check` (legacy) | Read-only env validation |
| `/preflight install` (legacy) | Full install (scripts + graphify + persistence + cron) |
| `/preflight --refresh` | Weekly hygiene loop (governance-check, ingest, graphify update + staleness-scan + drift report) |

**Output**: per-feature confirmation + summary table; drift report for `--refresh`.

## `/goal`

**Trigger**: `/goal`, `/milestone`, "set a milestone", "create a goal", "what's active".

**Purpose**: Manage persistent goals (`MILESTONES.md`) that survive sessions and compaction.

| Form | What it does |
|---|---|
| `/goal new "<name>" "<acceptance>"` | Create a Pending milestone |
| `/goal list` | Show all milestones grouped by status |
| `/goal active` | Show only Active (read by SessionStart bundle Section 3b) |
| `/goal activate M-NNN` | Pending → Active |
| `/goal close M-NNN` | Active → Done (timestamped) |
| `/goal block M-NNN "<reason>"` | Any → Blocked |
| `/goal tree M-NNN` | Milestone + its TODO.md subtasks |

**Convention**: one active milestone at a time (multiple allowed but flag it). Milestones answer "what should this session advance?"

## `/graphify`

**Trigger**: `/graphify`, `/graphify <query>`, "build the graph", "query the graph".

**Purpose**: Knowledge graph over codebase/docs/papers for cross-file navigation that costs no tokens.

| Form | What it does |
|---|---|
| `/graphify .` (or `graphify .`) | Build graph for cwd (AST-only is free; semantic needs LLM) |
| `graphify update .` | Refresh graph after code edits (cheap) |
| `graphify query "<question>"` | Traverse EXTRACTED + INFERRED edges instead of grep |
| `graphify path "A" "B"` | Find shortest connection path |
| `graphify explain "<concept>"` | Synthesis using KG neighborhoods |

**Output**: `graphify-out/GRAPH_REPORT.md` (god nodes, communities, knowledge gaps), `graph.html` (visual), Obsidian vault on `--obsidian`.

## `/govern`

**Trigger**: `/govern`, "check governance", "audit memory".

**Purpose**: Governance state + memory promotion lifecycle.

| Form | What it does |
|---|---|
| `/govern check` (or `/govern`) | Run `./scripts/governance/governance-check.sh`; surface failures + warnings prominently |
| `/govern promote` | Walk `memory/inbox.md` → propose canonical targets; explicit human confirm per item |
| `/govern onboard` | Interactive Q&A to capture this project's conventions into memory |
| `/govern init` | `./scripts/governance/governance-init.sh` (scaffold governance layer) |

**Output**: governance report; promotion candidates per item.

## `/codex` and `/codex-intake`

**Trigger `/codex`**: "pair-review this", "what does codex think", explicit invocation.

**Purpose**: Mandatory pair-programming default - pair with codex on any non-trivial decision/audit/scope/research.

| Form | What it does |
|---|---|
| `cat <file> \| codex exec -` | Direct invocation (Codex CLI) |
| `cat <prompt> \| ./scripts/governance/codex-pair.sh` | Quota-aware wrapper (queues on rate-limit, labels fallback) |

**Trigger `/codex-intake`**: "evaluate this external pattern", "should we adopt X".

**Purpose**: G0 - G5 Capability Intake pipeline for ingesting external ideas (Hermes patterns, blog posts, papers, etc.) into the project. Stages: detect → probe → spec → trial → adopt → retire.

## `/continuum`

**Trigger**: `/continuum start/step/append/status/done/block`.

**Purpose**: State machine for multi-session goal-pursuit work. Strict one-wake/one-action append-only.

| Form | What it does |
|---|---|
| `/continuum start "<goal>"` | Begin a continuum session |
| `/continuum step` | Run the next planned step |
| `/continuum append "<note>"` | Add to the session ledger |
| `/continuum status` | What's in flight |
| `/continuum done` | Mark complete |
| `/continuum block "<reason>"` | Halt with a recorded blocker |

**Note**: v0 is manual-fire only (no auto-cron). Use `/loop` or `/schedule` for recurring runs.

## `/council-maintenance`

**Trigger**: invoked periodically (weekly, per the cron mode in `skills/council-maintenance/SKILL.md`).

**Purpose**: Hygiene over `governance/councils/<timestamp>/` - archive old runs, surface unread chairman syntheses, detect council-overuse (more than 3 runs/7 days = procrastination signal).

## Skill discovery + onboarding

| Question | Answer |
|---|---|
| Which skills do I have available? | `claude --help` or look in `~/.claude/skills/` |
| Which skill fires when I type X? | See trigger phrases above; or invoke explicitly with `/<skill-name>` |
| How do I install a new skill? | Skills come from the preflight bundle on install; not separately installable |

## Skills NOT listed here

These are Claude Code primitives, not preflight skills:
- `/init` - initialize CLAUDE.md
- `/review` - review a PR
- `/security-review` - security review of pending changes
- `/loop`, `/schedule` - recurring task primitives
- `/update-config`, `/keybindings-help`, `/fewer-permission-prompts`, `/simplify` - Claude Code config helpers

Use these via Claude Code's native skill system; preflight doesn't modify them.
