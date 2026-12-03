# COMPLETED

Append-only log of finished work. Newest at top within each day. Each entry is semi-verbose: enough context that you or a future agent can understand the gravity without re-reading the session.

Distinct from:
- `TODO.md` (open backlog)
- `WORKING_ON.md` (active in-flight work)
- `STATUS.md` (current state of the project)

## Why this file exists

Memory is for surprising things. The graphify graph is for structure. Git log is for code change. None of those answer: *what got done, and what would have been left undone if we hadn't done it?* This file does. Reading it back six months later should give you the gravity, not just the actions.

## Entry format

Day header `## YYYY-MM-DD`, then one section per completed unit of work:

```
### HH:MM ZONE - <title>

**What**: <one sentence - what was done>
**Why it matters**: <one or two sentences - impact, gravity, what would have happened without it>
**Artifacts**: <files, commits, ADRs, task IDs, sessions - links or paths>

---
```

## Anti-patterns

- One-line "fixed bug" entries with no gravity context. If it doesn't deserve a second sentence on impact, it doesn't deserve an entry - leave it in `git log`.
- Aspirational entries ("integrated X" when X is half-shipped). This file is for completed work, not work-in-progress. Use `WORKING_ON.md` for active.
- Entries appended without the artifact pointers. Six months later "we shipped the priming hook" without a path is a sentence with no value. Always link.

## Auto-append

When the Continuation Contract is satisfied (per `methodology/PROTOCOLS.md`) on a non-trivial task, the agent appends a COMPLETED entry as part of the doneness gate. The Stop hook (`hooks/stop-completed-append.sh`) prompts the agent if the entry is missing.
