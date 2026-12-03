# skills/council-maintenance/

The `/council-maintenance` skill runs a 4-call subset of the full council, for
recurring upkeep questions rather than high-stakes decisions.

## Why this exists

The full council in `scripts/governance/council.sh` costs 11 model calls (5 lenses, 5 peer
reviewers, 1 chairman). That price is worth paying for an irreversible decision and
not for "what drifted this week." This skill runs 3 lenses (contrarian, executor,
first-principles) plus a chairman synthesis, skips peer review, and writes one
retrospective file instead of a full session tree.

It also holds the guardrails that keep a review habit from becoming
procrastination: it refuses validation-seeking questions, redirects multi-option
high-stakes questions to the full council, and refuses to run once the combined
budget of 3 runs in 7 days is spent.

Invoke it for weekly review, a second-order check after a constitutional change, or
drift assessment after a run of integrations. Aliases: `/council:maintain`,
`/maintain`.

## Files

| File | What it is |
|---|---|
| `SKILL.md` | The full reference: trigger modes and their context payloads, the three stages, the retrospective format, auto-routing of the chairman's `LOG TO:` line, and the refusal rules. |

Playbooks come from `governance/templates/audits/playbooks/council/`. Nothing here
runs on its own.

## Do you need this

No. It is optional and ships as source only - `install.sh` does not copy it into
`~/.claude/skills/`. The full council does not depend on it. Deleting the folder
breaks nothing; remove the matching line in
`governance/templates/memory/active/workflow.md` as well. Each run spends 4 model
calls.

**Personal preference:** running a recurring multi-lens pass at all is the repo
owner's habit. Drop the folder to spend the call budget only on decisions.
