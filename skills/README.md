# skills/

Seven Claude Code skill definitions shipped with this bundle, each one a slash
command that tells the agent how to drive a workflow whose real implementation
lives in `scripts/`.

## Why this exists

A Claude Code skill is a markdown file (`<name>/SKILL.md`) with YAML frontmatter
(`name`, `description`, optional `trigger`). Claude Code loads it when the user
types the matching slash command, or when the description matches what the user
asked for. It's instructions for the agent, not executable code. Nothing in this
folder runs on its own.

These workflows are skills rather than plain docs because the shell drivers behind
them have flags, ordering constraints, and refusal conditions that an agent
otherwise gets wrong or skips: which reviewer to pass to `adversarial-audit.sh`,
that a maintenance council refuses to run more than three times in seven days,
that `/continuum step` takes exactly one action and stops. The SKILL.md pins the
calling convention, the failure modes, and what the agent may not claim when a
dependency is missing.

## What each one is

| Folder | Trigger | What it does | Driver |
|---|---|---|---|
| `govern/` | `/govern` | Governance surface: state check, memory capture and promotion, Cedar gate queries, adversarial audits, the golden-suite regression run, onboarding. Largest day-to-day entry point. | `scripts/governance/governance-check.sh`, `memory-promote.sh`, `agent-gate.sh`, `adversarial-audit.sh` |
| `graphify/` | `/graphify` | Build and query the code knowledge graph (build, update, `query`, `path`, `explain`, exports). 1424 lines. | the `graphifyy` pip package |
| `goal/` | `/goal`, `/milestone` (description-matched, no `trigger:` key) | Create, activate, close, and block milestones in `MILESTONES.md`, which the SESSION_START bundle reads back after compaction. | `scripts/extras/milestone.sh` |
| `codex/` | `/codex:rescue` (aliases `/codex`, `/codex review`) | Run the Codex CLI as a second-opinion reviewer over a git range, normalize findings, and append critical ones to `OPERATOR_QUEUE.md`. | `scripts/governance/adversarial-audit.sh --reviewer codex_reviewer` |
| `codex-intake/` | `/codex:intake` | Six-gate quarantine pipeline (G0 intake through G5 doctrine) for external code, tools, or datasets before they enter the tree. G5 is human-only by design. | `scripts/governance/upstream-entry-from-intake.sh` |
| `council-maintenance/` | `/council-maintenance` (aliases `/council:maintain`, `/maintain`) | A 4-call subset of the 11-call council (3 lenses, no peer reviewers) for recurring upkeep questions. Writes one retrospective file. | `scripts/governance/council.sh` playbooks |
| `continuum/` | `/continuum` | Append-only state machine for multi-session goals: one wake, one bounded action, explicit blockers. | `scripts/extras/continuum.sh` |

## Which of these get installed

`install.sh` copies exactly two of them into `~/.claude/skills/`: `graphify` and
`govern`. It also copies the repo-root `SKILL.md` in as `/preflight`. The other
five (`goal`, `codex`, `codex-intake`, `council-maintenance`, `continuum`) ship as
source only. To make one of them available, copy it yourself:

```
cp -r skills/goal ~/.claude/skills/goal      # personal scope
cp -r skills/goal .claude/skills/goal        # project scope
```

Note that `/preflight --goal` installs `scripts/extras/milestone.sh` and seeds
`MILESTONES.md`; it doesn't copy `skills/goal/SKILL.md`.

## Do you need this folder

No. Skills are a convenience layer over `scripts/`; every workflow here can be run
by calling the shell script directly (see `docs/COMMANDS.md`). If you delete this
folder, `install.sh` skips the two copy steps without failing (both are guarded by
`-f` checks) and install still completes. Two smaller things break:
`scripts/governance/governance-check.sh` uses `governance/templates/ + skills/govern` as the
marker that this repo *is* the bundle rather than a project consuming it, and
`scripts/lifecycle/preflight-upgrade.sh` / `preflight-doctor.sh` diff the installed
`~/.claude/skills/govern/SKILL.md` against the copy here.

To install without any skills, delete or rename this folder first, or cut the
graphify block (`install.sh` 327-339) and the govern block (354-368).

## Caveats

- **`uninstall.sh` doesn't remove installed skills.** It cleans cron, the startup
  script, the `.bashrc` entry and the sync daemon. Remove
  `~/.claude/skills/{graphify,govern,preflight}` by hand.
- **`docs/SKILLS.md` is stale on `/council-maintenance`.** It describes the skill
  as archiving old council runs. The SKILL.md here describes a 4-call subset
  council. The SKILL.md is the live behavior.
- **The two `codex*` skills need a third-party CLI** (`npm i -g codex-cli`) and an
  account with that vendor. Both degrade rather than fail, falling back to Ollama
  reviewers, but the degraded path is weaker than what the file describes.
- **`continuum` is v0 and manual-fire.** There's no scheduler; a human or an
  external wakeup has to call `/continuum step` again. Don't read it as autonomy.
- **`graphify/SKILL.md` is a modified copy** of the skill the `graphifyy` package
  ships, by Safi Shamsi and the Graphify contributors (Apache-2.0, earlier portions
  MIT; licence texts and NOTICE in `graphify/`). It's kept because the packaged
  version lags on Ollama routing. It can drift from the installed package.
- **Council and audit skills spend model calls.** `/council-maintenance` is 4 per
  run, the full council 11, and `/codex:rescue` a second model pass over every
  non-doc diff. That's real cost per invocation.

## Personal preference, not technical necessity

Four of these encode the repo owner's working style rather than anything the
governance layer requires:

| Skill | The opinion | How to drop or invert it |
|---|---|---|
| `codex/`, `codex-intake/` | Non-trivial changes get a review from a *different vendor's* model before being called done | Delete both folders and the two `skills/codex*` lines in `governance/templates/memory/active/workflow.md`. `/govern audit` still runs the Ollama reviewers. To invert the vendor rule, point `.agent/audit-agents.yaml` at whatever reviewer you prefer. |
| `council-maintenance/` | Recurring multi-lens review is worth the call budget | Delete the folder. Nothing else depends on it; the full council in `scripts/governance/council.sh` is independent. |
| `goal/` | Work should be tracked as persistent milestones above tactical tasks | Delete the folder and run `/preflight --goal --remove`. The SESSION_START bundle degrades to an empty milestone section. |
| `continuum/` | Long-running goals deserve an append-only ledger separate from milestones | Delete the folder and `scripts/extras/continuum.sh`. Nothing else reads `.agent/continuum/`. |

`govern/` and `graphify/` are the two that are load-bearing for the rest of the
bundle. The other five are additive.
