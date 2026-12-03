---
name: continuum
description: Continuous goal-driven execution loop. Hand the agent a multi-step goal; it advances one bounded action per wake, appends to a progress log, and surfaces blockers explicitly. Minimum-viable per codex 2026-05-16 - no automated cron yet; user or ScheduleWakeup re-fires manually
trigger: /continuum
---

# /continuum

State machine for goal-driven autonomy. Append-only progress log. One wake = one bounded action. Surfaces blockers; never silently re-tries.

## Usage

```
/continuum start <goal-text>          # start a new continuum (assigns ID, writes goal)
/continuum step [<id>]                # take ONE next action against the goal; append to progress
/continuum status [<id>]              # show goal + progress + status (active|blocked|done)
/continuum list                       # list all continuums + status
/continuum done <id>                  # mark done explicitly (no auto-detection)
/continuum block <id> <reason>        # mark blocked; surfaces in OPERATOR_QUEUE.md
```

If `<id>` is omitted, operates on the most recently active continuum.

## Behavior contract (per codex 2026-05-16 scope review)

- **Strict one-wake/one-action**: each `step` invocation takes EXACTLY ONE next action, then stops. No multi-action chains in a single wake. Prevents runaway loops.
- **Append-only progress**: `.agent/continuum/<id>/progress.md` is append-only. Never rewritten. Audit-able.
- **No automated scheduling in v0**: re-firing is the caller's responsibility - manual `/continuum step <id>` invocation, or `ScheduleWakeup` from outside this skill. We don't trust the loop enough yet to self-fire.
- **Blockers explicit**: any tier-3 ambiguity (per `clarify-before-assume` principle) → status=blocked + reason logged. Caller must explicitly resolve before next step.
- **No fake intelligence**: this is a state machine, not a planner. It tracks what's been done; the agent doing each step decides what's next.

## State layout

```
.agent/continuum/<id>/
├── goal.md          # original goal text (immutable after start)
├── progress.md      # append-only log: each step adds a timestamped entry
└── status           # one of: active | blocked | done
```

## Example

```
/continuum start "migrate 3 demo repos to Cedar bundle and report effectiveness"
→ id: 20260516T120000Z; goal written; status=active

/continuum step
→ reads goal + last progress entry; takes next action; appends to progress

[some time later]

/continuum status
→ goal: "migrate 3 demo repos..."
→ progress: 3 entries
→ status: active (next: install bundle in repo 2)
```

## Driver

`scripts/extras/continuum.sh` is the underlying state machine. The skill dispatches user-typed slash commands to it.
