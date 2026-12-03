# templates/methodology-tree/

A self-contained doctrine tree that can be forked on its own, without adopting the policy gate or
any other part of this bundle.

## Why it exists

Not everyone wants an enforcement layer. Some people want the written half: a constitution, a set
of principles, and protocols for how work gets done. This tree is that half, packaged so it can
be lifted out cleanly.

`governance/METHODOLOGY_STANDALONE.md` explains how to fork it alone.

## Structure

| Path | What it holds |
|---|---|
| `CONSTITUTION.md` | Project intent: what this is, what it is for, what must stay true |
| `PRINCIPLES.md` | Durable engineering defaults and when each one applies |
| `PROTOCOLS.md` | Procedures, including the full per-field guidance for the Continuation Contract |
| `decisions/` | Decision records for this tree |
| `insights/` | Things learned that are not yet rules |
| `retrospectives/` | Session and milestone reviews |

## Relationship to the rest of the bundle

These are templates, not the live doctrine of this repository. This project's own live files are
`AGENTS.md`, `CLAUDE.md` and `governance/templates/CONSTITUTION.md` at the root. Editing files
here changes what new projects get scaffolded, not how this repository behaves.

The three-way split is deliberate: a constitution states intent and rarely changes, principles
state defaults, protocols state procedure and change most often. Collapsing them into one
document is a reasonable simplification if the separation feels like overhead.

## Do you need this?

No. Nothing executes it. It is prose scaffolding for projects that want the methodology without
the machinery. Delete it and only `governance-init.sh` notices, having one fewer tree to copy.
