# memory/

This repository's own working memory - the live instance of the lifecycle whose
template ships at `governance/templates/memory/`.

## Why it exists

Doctrine files answer "what are the rules." This directory answers "what did we learn,
and has it become a rule yet." A durable preference a human states mid-session, or a
failure a session hit and diagnosed, is worthless if it evaporates at the next
compaction. Capturing it here is the first half of the promote-don't-repeat loop; the
second half is `governance/PROMOTION_QUEUE.md`, where a captured statement becomes a
tracked candidate for a canonical doc.

Nothing here is authoritative. `governance/templates/CONSTITUTION.md` ranks current
repo state above memory, and `AGENTS.md` forbids treating an inbox entry as binding.
These are notes on their way to becoming rules, or on their way to being discarded.

## Files

| File | What it holds | Written by | Read by |
|---|---|---|---|
| `inbox.md` | Durable instructions captured verbatim, dated, with a promotion target and a status line | `scripts/governance/memory-promote.sh capture`, or the agent directly | `memory-promote.sh list`, `scripts/session/context-pack.sh`, `hooks/session-start-prime.sh` |
| `failures.md` | Append-only failure ledger: what broke, root cause, the lesson | the agent after a diagnosed failure | `scripts/extras/failure-replay.sh`, the session-start bundle |

An entry in `inbox.md` carries its own end state. Once its rule is written into a
canonical doc it is marked `promoted` with the target path, which is what makes the
file a queue rather than a log. `failures.md` is the opposite by design: append-only,
nothing is ever promoted out of it, because a past failure stays true.

## Not shipped

`.gitignore` excludes `memory/*` and re-includes only this README. The contents are a
per-author ledger of working notes - useful to whoever is mid-flight in this repo,
noise to anyone reading the published bundle. An adopting project gets the empty
skeleton from `governance/templates/memory/` via `scripts/governance/governance-init.sh`, not
these entries.

## Do you need it?

Yes, if you want the promotion loop. `scripts/governance/governance-check.sh` looks for the
memory skeleton, `context-pack.sh` folds active memories into the session-start
bundle, and `memory-promote.sh` writes here. Delete the directory and the gate, the
hooks, and the test suites still pass - you lose the mechanism that stops a human
having to state the same correction twice.

The split between `inbox.md` and `failures.md` is a preference. Both are dated
append targets and one file would work; keeping them apart means the session-start
bundle can inject past failures without also injecting every unpromoted idea.
