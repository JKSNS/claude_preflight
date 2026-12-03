# INSIGHTS

Captured reasoning chains. The *why* behind decisions, kept separate from the decisions themselves so future agents can recover the thinking, not just the conclusion.

An insight is worth capturing when:

- A non-obvious choice was made and the reasoning will not survive in code or commit messages.
- A trade-off was accepted whose cost will surface later.
- An alternative was considered and rejected for reasons that are not self-evident.
- An incident produced a lesson that should outlive the incident's resolution.

If the reasoning is obvious from the diff, do not write an insight. The bar is "future-me will not figure this out from the artifact alone."

## Format

One file per insight. Filename: `<YYYY-MM-DD>-<short-slug>.md`. Inside:

```
# <one-line title>

Context:                <what the situation was; what triggered the decision>
Decision:               <what was chosen>
Alternatives considered: <each one, with the single sentence reason it lost>
Trade-offs accepted:    <what cost we accepted by choosing this; what we gave up>
What we'd do differently: <if any - leave blank until evidence accumulates>
References:             <commits, ADRs, incidents, prior insights>
```

## Anti-staleness

Insights are not living documents - they are dated reasoning snapshots. Do not edit an insight to reflect later understanding; write a new insight that supersedes it and link the two. The history of how thinking changed is itself useful.
