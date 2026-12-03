# skills/continuum/

The `/continuum` skill: an append-only state machine for goals that span more than
one session.

## Why this exists

A multi-session goal normally lives in the agent's context, which means it is lost
at compaction. Continuum moves it to disk: a goal file immutable after start, a
progress log that is only ever appended to, and a status of
`active | blocked | done` that is set explicitly rather than inferred. One `step`
takes exactly one bounded action and stops, so a wrong turn costs one action rather
than a runaway chain, and blockers are recorded instead of retried silently.

Invoke it when a goal will outlive the current session and the next session should
resume from written state rather than from memory.

## Files

| File | What it is |
|---|---|
| `SKILL.md` | The full reference: subcommands (`start`, `step`, `status`, `list`, `done`, `block`), the behavior contract, and the `.agent/continuum/<id>/` state layout. |

`scripts/extras/continuum.sh` is the state machine. This folder only tells the agent how
to drive it.

## Do you need this

No. It is optional and ships as source only - `install.sh` does not copy it into
`~/.claude/skills/`. Nothing else reads `.agent/continuum/`, so deleting this
folder and `scripts/extras/continuum.sh` removes the feature cleanly.

This is v0 and manual-fire: there is no scheduler, so a human or an external wakeup
has to call `/continuum step` again. It is a ledger, not autonomy.

**Personal preference:** keeping long-running goals in a ledger separate from
`MILESTONES.md` is the repo owner's split. If you prefer one tracker, drop this and
use the milestone workflow for both.
