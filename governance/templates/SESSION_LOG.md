# SESSION LOG

Lightweight per-turn log. One line per meaningful turn. The point is a scannable trace of what the agent did across a session, not a transcript.

Distinct from `STATUS.md` (the post-work state report) and `WORKING_ON.md` (current activity). The session log is the *history* of how a session unfolded - useful for debugging agent behavior, recovering from a derailed session, and building intuition for what work patterns repeat.

Appended by the (planned) `UserPromptSubmit` prompt-tracker hook. Agents may also append manually for off-prompt actions worth recording.

## Format

```
<YYYY-MM-DD HH:MM>  <agent>  <one-line summary of what happened in this turn>
```

A "meaningful turn" is one where the agent took action, made a decision, or learned something the next turn should know. Pure clarification questions and trivial reads do not need entries.

## Today

> Newest at top, within today's section.

## Prior days

> Collapsed. One day per heading. Older than 30 days are pruned to the headline counts only:
>
> ```
> ## YYYY-MM-DD - N turns, M files touched
> ```
>
> Detailed entries older than 30 days are archived (not deleted) under `methodology/insights/sessions/<YYYY-MM>.md` for any session worth keeping.
