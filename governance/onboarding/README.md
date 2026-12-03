# governance/onboarding/

The 20-question intake bank that `scripts/governance/govern-onboard.sh` walks when bootstrapping a new
project's doctrine.

## Why it exists

Doctrine written from session memory is doctrine about the wrong project. `AGENTS.md` forbids
drafting a constitution that way, so there has to be a structured way to collect the facts
first: what the project is, what it touches, what the agent may do, what it may never do. This
file is that list, held in one place so the interactive script and the agent-driven path ask
the same questions.

Every question names a `landing` doc, so an answer has a destination before it is given rather
than becoming loose notes.

## Files

| File | What it is |
|---|---|
| `questions.md` | The question bank. 20 questions across 7 categories (identity, stakes, stack, agent permissions, workflow, communication, history), plus a closing section of inference shortcuts telling an autonomous agent which questions it may derive and which it must ask a human. |

The file is both prose and data. `govern-onboard.sh` regex-parses `### Q<N>` headings and the
`**prompt**`, `**default**`, and `**landing**` fields under each. `**policy_hint**` is advisory:
no script reads it, it tells whoever drafts the policy whether that answer should produce a
`policy-map.md` row.

Answers are written to `.agent/onboarding-answers.yaml`. `--apply` appends each one as a
candidate in `governance/PROMOTION_QUEUE.md` rather than mail-merging into the doctrine docs,
so the wording is still written per project.

## Editing it

Add or remove question blocks freely; the parser is generic. One coupling to know about: the
per-tier question subsets are hardcoded by ID in `scripts/governance/govern-onboard.sh` (tier 0 asks 5,
tier 1 asks 13, tier 2 asks 16, tier 3 asks all 20). A new question is only asked below tier 3
if you add its ID to those lists.

The questions and their defaults are personal preference, not machinery. The default tier of 1,
the terse output style in Q16, and the forbidden-operations list in Q12 are one person's
opinions about how an agent should behave. Rewrite them for your project.

## Do you need it?

Only if you use the onboarding flow. `scripts/governance/governance-init.sh` copies this file into the
target project, and `govern-onboard.sh` exits with an error if it cannot find it in any of its
search paths. Nothing else reads it: deleting the file leaves the policy gate, the hooks, and
the test suites unaffected, and costs you the intake script.
