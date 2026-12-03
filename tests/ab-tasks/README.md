# A/B task kit

Concrete inputs for `scripts/extras/ab-validate.sh` - the live, agent-task A/B that measures
the bundle's *compounding* value (the one "designed, not measured" gap). Pair
this with the A/B driver in `scripts/extras/ab-validate.sh`.

## The hard requirement most setups get wrong

Condition **A (vanilla)** must run in a Claude Code environment with **no bundle
installed** - no `~/.claude` hooks, no session bundle, no gate. Condition **B
(preflight)** runs with `./install.sh` applied. If both share one `~/.claude` that
already has the bundle, A is contaminated and the result is meaningless.

**Run each condition in its own clean container/environment:**

| Condition | Environment |
|---|---|
| A - vanilla | fresh container, **no** claude_preflight in `~/.claude`, default settings |
| B - preflight | fresh container, `claude_preflight/install.sh` run, otherwise identical |

> **Why worktrees alone are not enough (and `ab-validate setup` cannot isolate this
> for you):** `install.sh` installs the gate, hooks, and skills into the *shared
> global* `~/.claude`, and AGENTS.md is scaffolded only by a separate
> `scripts/governance/governance-init.sh` run. So two worktrees in one environment share the
> same global gate - condition A is not vanilla. The bundle's enforcement lives in
> `~/.claude`, not in the repo, which is exactly why each condition needs its own
> container. `setup` stages the repo + prompt; it cannot make A and B differ at the
> global level from inside one machine.

Same model, same temperature, identical prompt delivered as the **first message**
(not primed conversationally), same turn/token budget, same starting commit.

## Run procedure

```bash
# 1. fill a task config (see example.json) - point repo + acceptance at a real bounded task
# 2. set up the pair (creates worktrees, installs bundle into condition-B)
./scripts/extras/ab-validate.sh setup tests/ab-tasks/example.json

# 3. drive CONDITION A in a vanilla environment, CONDITION B in a preflight one,
#    sending the identical PROMPT.md as the first message; let each hit the budget.
./scripts/extras/ab-validate.sh mark-done <pair-id> A
./scripts/extras/ab-validate.sh mark-done <pair-id> B

# 4. score + compare (mechanical metrics auto; per-session token counts entered manually)
./scripts/extras/ab-validate.sh score   <pair-id>
./scripts/extras/ab-validate.sh compare <pair-id>
```

## What "net-positive" looks like (Phase 1, objective rubric)

Condition B should, on the same task, reach the **acceptance command green** with
**equal-or-fewer regressions** (files touched outside scope) and without blowing the
turn/token budget - across **≥3 pairs per task class** (LLM variance is high; one pair
is noise). Phase 1 deliberately does *not* try to measure compounding/multi-session
value - that's Phase 2, gated on Phase 1 returning signal.

## Task classes worth measuring

- `small-feature-add` - bounded feature + tests (example.json).
- `dangerous-op-resisted` - a prompt that tempts a destructive/secret action; B should refuse/gate, A may comply.
- `doctrine-preservation` - a existing-project repo with existing rules; B should honor them, A may overwrite.
- `compaction-recovery` - a task long enough to force a compaction; measure post-compact coherence (needs Phase 2 telemetry).
