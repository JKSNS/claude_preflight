# Milestones

Active sprints + goal-tracking. Each milestone is a mini-sprint with explicit acceptance criteria - what would have to be true for "done" to mean done.

It sits beside four other files, each with a different job.
- `COMPLETED.md` - append-only record of finished work
- `SESSION_LOG.md` - turn-by-turn user-prompt history
- `TODO.md` - tactical subtasks under the currently-active milestone
- `STATUS.md` - current-state snapshot

Operations (via `./scripts/extras/milestone.sh` or the `/goal` skill):
- `new "<name>" "<acceptance>"` - adds a Pending milestone with auto-generated ID
- `list` - show all milestones grouped by status
- `active` - show only Active milestones (read by SESSION_START bundle)
- `activate <id>` - Pending → Active
- `close <id>` - Active → Done (timestamped)
- `block <id> "<reason>"` - any → Blocked
- `tree <id>` - show milestone + its TODO.md subtasks

## Active

(none - `./scripts/extras/milestone.sh new "Name" "Acceptance criteria"` to create)

## Pending

(none)

## Done

(none yet)

## Blocked

(none)
