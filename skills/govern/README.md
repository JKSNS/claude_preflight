# skills/govern/

The `/govern` skill: the day-to-day entry point to the governance layer that
`/preflight govern` installs into a project.

## Why this exists

The governance layer is a dozen shell scripts with their own flags and ordering
rules. `/govern` is the single surface over them, so the agent does not have to
remember which script captures a memory versus which one promotes it. It covers
state checks, memory capture and promotion, Cedar gate queries, the adversarial
audit, the golden-suite regression run, onboarding, and cross-project memory
ingest. It also pins the authority model those subcommands act under: the
constitution beats other prose, executable gates beat agent judgment, and the agent
that wrote a non-doc change may not be the one that approves it.

Invoke it to read governance state, capture a durable rule, or check a change
against the policy gate. With no subcommand it runs `/govern check`.

## Files

| File | What it is |
|---|---|
| `SKILL.md` | The full reference: every subcommand, the script each one calls, the promotion targets for a captured rule, and the authority model. |

Real work happens in `scripts/governance/governance-check.sh`, `memory-promote.sh`,
`agent-gate.sh`, `adversarial-audit.sh` and their neighbors. Nothing here executes.

## Do you need this

Yes, in practice. This is one of two skills `install.sh` copies into
`~/.claude/skills/`, and it is the main way the governance layer gets used.

Every subcommand can still be run by calling its script directly, so deleting the
folder does not disable governance. Two smaller things break:
`scripts/governance/governance-check.sh` uses `governance/templates/` plus `skills/govern` as
its marker that this repo is the bundle rather than a project consuming it, and
`scripts/lifecycle/preflight-upgrade.sh` and `preflight-doctor.sh` diff the installed copy of
`SKILL.md` against this one.
