# OPERATOR QUEUE

Actions that require the human operator. The single place agents append items that the human must see, approve, or resolve. Distinct from `TODO.md` (general backlog) - this file is exclusively for items the agent cannot resolve without human intervention.

The `/codex:rescue` skill (and other agent recovery flows) auto-append here. The human is the only party that marks an item resolved.

## Format

Append-only table. Newest at the bottom. One row per action.

| TS                  | severity | source              | action                                                | resolution |
|---------------------|----------|---------------------|-------------------------------------------------------|------------|
| <YYYY-MM-DD HH:MM>  | P0|P1|P2 | <skill / agent / hook that surfaced it>              | <what the human is being asked to do or decide>      | <empty until resolved; then short note + date>      |

Severity:

- **P0** - agent is blocked; project state may be at risk; the human must act.
- **P1** - agent is degraded but proceeding; the human should review when next available.
- **P2** - informational; the human should know but no action is strictly required.

Resolution column stays empty while the item is open. When the human resolves it, they (or the agent on their explicit instruction) write a one-line note plus the date. Resolved rows stay in the table - this file is the audit trail.

## Anti-staleness

If a P0 item has been open for more than 24 hours, the agent must surface it again proactively in the next status update. P0 items are not allowed to age silently.

## Open items

> No open items.
