# WORKING ON

Active work. What is in flight right now, in this project, by whoever is currently driving. Distinct from `TODO.md` (the full backlog) and `STATUS.md` (what is true after a unit of work completes).

This file answers: "if I sit down at this project right now, what was the last person doing?"

**Anti-staleness rule.** If the modification time of this file is more than 24 hours old, it is presumed stale. The next agent to touch the project must either regenerate it from current repo state or explicitly note in the header that work paused (with the date and reason). A stale `WORKING_ON.md` is worse than no file - it lies about the project's state.

## Current task

> One paragraph. The single thing being worked on right now. Not a list. If there is more than one thing, pick the primary one and put the others under "Open blockers" or move them to `TODO.md`.

## Files in motion

> Bullet list of files currently being edited or about to be edited. One line per file: path - one-sentence purpose of the change.

## Open blockers

> What is preventing the current task from finishing. Each blocker as a single line: who or what is blocking, what unblocks it, expected unblock time if known.

## Last verified state

> One paragraph or short bullet list. The most recent thing that was checked, run, or observed - not what is assumed. Date the check. If the last verification is more than a session old, say so.

## Paused

> If work is paused, replace the sections above with a single block:
>
> ```
> Paused on: <YYYY-MM-DD>
> Reason:    <why work stopped>
> Resume by: <what needs to happen to resume>
> ```
>
> The file is still useful while paused - it tells the next agent why nothing has moved.
