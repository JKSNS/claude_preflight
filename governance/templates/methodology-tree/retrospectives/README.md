# RETROSPECTIVES

Per-branch post-mortems. One file per significant branch - usually a feature branch or a release - capturing how the work went.

A retrospective is a slide deck in markdown form: short, structured, scannable. It is written *after* the branch merges (or is abandoned), while the work is still fresh.

## When to write one

- A non-trivial branch: more than a few commits, more than one session, or any outside review.
- A branch that produced a surprise: unexpected difficulty, unexpected ease, scope drift, or failed approach.
- Any branch that was abandoned. The reasons it failed are as valuable as the reasons something succeeded.

Routine bug fixes and one-line changes do not need retrospectives. The bar is "future contributors can learn something."

## Format

One file per branch. Filename: `<YYYY-MM-DD>-<branch-name>.md`. Sections:

```
# <branch name>

## Origin
Why this branch existed. The problem or opportunity that triggered the work. Cite the originating issue, ADR, or insight.

## Decisions
The choices made along the way that mattered. Link to ADRs where they exist; summarize where they don't. One bullet per decision.

## Mistakes
What went wrong, what we missed, what we'd avoid next time. No blame - the goal is recoverable lessons. Link to the commits or events.

## Evolution
How the plan changed from start to finish. Where the work ended up versus where it started. What the diff between intent and outcome reveals.

## Lessons promoted
Where the lessons from this retrospective went next: new ADRs, new insights, new entries in `governance/ANTI_PATTERNS.md`, new principles, new protocols.
```

## Anti-staleness

Like insights, retrospectives are dated snapshots. Do not rewrite a retrospective; if your understanding changes later, write a new insight that supersedes the relevant section and link the two.
