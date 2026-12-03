<!-- This file is read first by every fresh agent. Keep under 150 lines on purpose. -->
---
tier: methodology
last-reviewed: 2026-05-14
---

# CONSTITUTION

Project doctrine. The first read for any agent picking up work in this repository. Broader in scope than `governance/CONSTITUTION.md` - this answers *what the project is and why*; the governance constitution answers *what an agent may and may not do*.

If the two ever conflict, the governance constitution wins on agent behavior; this file wins on project intent.

## Mission

> Replace this paragraph with one paragraph stating what this project exists to do, for whom, and what changes in the world if it succeeds. Keep it to four sentences. Specific, not aspirational. If you cannot finish it without marketing language, the mission is not yet clear enough to write down.

## Success metric

> Replace with one line: the single measurement that tells you whether the mission is being accomplished. Source the number (where it is measured, how often, by whom). One metric, not a dashboard.

## Invariants

Properties that must hold for the project to remain itself. Loss of any P0 invariant is an existential failure; loss of a P1 is a serious regression; loss of a P2 is a cleanup task.

```
### <P0 | P1 | P2>: <short name>

Statement: <one sentence in plain language>
Why:       <reason this matters to the mission>
Source:    <human mandate | incident | external requirement | derived>
Detected:  <how a violation would be noticed - test, audit, metric, manual>
```

> Replace this section with the project's actual invariants. Aim for three to seven entries total. More than ten and the file is no longer load-bearing.

## Out of scope

> Replace with one paragraph naming the things this project deliberately does not do, even though adjacent projects might. Out-of-scope statements prevent the most common failure mode: silent expansion of the project beyond what the team can sustain. Be specific about the temptation being refused.

## Authority hierarchy

1. This file states project intent. The governance constitution (`governance/CONSTITUTION.md`) states agent rule-of-law.
2. Executable gates (`governance/policy/cedar/*.cedar`, hooks, CI) override prose in either file when an action is being decided.
3. Human-approved amendments under `governance/amendments/` are the only path to changing either constitution.

## See also

- `governance/CONSTITUTION.md` - agent rule-of-law and amendment process
- `governance/AGENTS.md` - behavior contract for any agent in this repo
- `governance/ANTI_PATTERNS.md` - known failure modes with provenance
- `methodology/PRINCIPLES.md` - load-bearing project beliefs
- `methodology/PROTOCOLS.md` - procedures for recurring situations (incl. vendor-in)
- `methodology/decisions/` - architecture decision records
- `methodology/insights/` - captured reasoning chains
- `methodology/retrospectives/` - branch-level post-mortems
- `UPSTREAM.md` - vendor-in provenance + methodology log (gated by `governance/policy/cedar/upstream.cedar`)
- `COMPLETED.md` - append-only log of finished work with gravity context
- `UNIVERSAL_PATTERNS.md` - distilled cross-project patterns the bundle ships with
