# memory/active/

Entries currently shaping how the agent behaves in this project.

## What this state means

A note reaches `active/` once it has been sorted out of `inbox.md` and judged worth keeping. The
agent reads these at session start, so an entry here influences behavior immediately, but it is
not yet enforced by anything.

An entry leaves `active/` in one of three directions:

| Destination | When |
|---|---|
| `../promoted/` | It became a documented rule or a policy the gate enforces |
| `../stale/` | It was true once and no longer is |
| `../rejected/` | It was considered and deliberately declined |

## The files here are examples

`deployment.md`, `security.md` and `workflow.md` ship as worked examples so the expected format
is obvious. They describe one project's conventions. Replace them with your own rather than
inheriting them.

## Do you need this?

Only if you use memory promotion. Delete it and nothing breaks; the session bundle reports that
no constraints were loaded.
