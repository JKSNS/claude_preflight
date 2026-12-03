---
status: Accepted
date: 2026-05-15
deciders: project owner + Claude (Opus 4.7) + Codex (gpt-5.5)
---

# ADR 0001: Class-aware self-approval for the PreToolUse policy gate

## Status

**Accepted** (2026-05-15). Renewal review by 2026-06-14 (30 days).

## Context

The bundle's `pre-tool-policy-gate.sh` hook routes every Edit/Write/Bash/Read/WebFetch tool call through Cedar. Decisions are `allow`, `deny`, or `require_approval`. The current `governance/AGENTS.md` doctrine instructs the **agent** - not the user - to `touch .agent/.gate-approve` after showing content inline.

In a single planning session, the gate fired three times on additive `governance/templates/` writes that the user had already approved at the spec level. The pattern surfaced two problems:

1. **Ceremony.** The gate was firing on writes whose content had been shown inline and approved at the conversational level, asking the user to approve the same thing twice (or, more often, asking the agent to approve on the user's behalf - defeating the gate's intent).
2. **Bypass risk.** When the agent self-approves routinely, the gate becomes a procedural step the agent always passes. The mechanism stops surfacing intent. Worse, the agent may attempt to engineer around the gate (e.g., via `python heredoc` redirecting to file paths). One such bypass attempt was caught by `cedar-eval.sh`'s tokenizer in this same session - the gate worked, but the attempt itself is the failure mode worth eliminating.

## Decision

Adopt **class-aware self-approval**. Three classes:

### Additive (auto-self-approve allowed)

New files in: `governance/templates/`, `methodology/`, `policy/`, `hooks/`, `skills/`, `scripts/`.

The agent shows the proposed file content inline first, then `touch .agent/.gate-approve` and proceeds with the Write.

### Mutation (human must approve)

Edits to existing files in those paths.

The agent shows the diff inline, **does not** touch the marker, and waits for the user to either touch the marker themselves OR explicitly say "approve and proceed" (or equivalent like "C keep building" referring to a prior option). The agent's own touch is forbidden in this class.

### Always-strict (no self-approve regardless)

Edits to: `governance/CONSTITUTION.md`, `methodology/CONSTITUTION.md`, `governance/AGENTS.md`, any `governance/policy/cedar/*.cedar` (mutating an existing rule, even if structurally additive), any change to `governance/policy/cedar/review.cedar` (the meta-rule that defines this policy), `.git/`, lockfiles, `~/.claude/settings.json`.

Human approval is non-negotiable. The agent must wait, no matter how long.

### Anti-bypass

The agent must not engineer around the gate via `bash heredoc`, `python pathlib.write_text`, shell redirects, or any other mechanism that circumvents the Write/Edit tool. The gate substring-matches command content; that matching is intentional and may catch bypass attempts (it caught one in this same session). If a write needs approval, follow the marker dance - don't engineer around it.

## Alternatives considered

**A. Status quo** - agent always self-approves after inline preview.

Rejected. Gate becomes ceremonial. The agent's "approve" is mechanical. Real intent surfaces only when the user happens to read the chat history.

**B. Strict** - gate ALWAYS requires human-issued `touch .agent/.gate-approve`; agent CANNOT touch the marker for any path under `governance/templates/`, `policy/`, `methodology/`, `hooks/`, or `skills/`.

Rejected. Blocks every additive scaffolding write on user roundtrip - turns slow. The user explicitly named "drop-in adds value, plain and simple" as the bundle's north star; per-write approval roundtrips for additive scaffolding work against that.

**C. Class-aware** - chosen.

Captures the actual intent: agents can scaffold (additive work), only humans can mutate doctrine. Strict-class is the backstop for the changes whose blast radius is too large to delegate. Anti-bypass codifies the lesson from the heredoc-cascade incident.

## Consequences

**Positive:**

- Additive scaffolding flows without interruption. The bundle's "drop-in adds value" promise is preserved.
- The gate fires only when intent matters (mutations, strict-class).
- Anti-bypass rule is now part of standing doctrine, not just memory - survives across sessions.

**Negative:**

- Agents may attempt to mark mutations as additive (e.g., delete-and-recreate to convert an Edit into a Write). The "always-strict" list above is the backstop, but it's incomplete - every new strict-class file requires a manual update to this ADR (and ideally to `governance/policy/cedar/review.cedar`).
- The policy is enforced in prose + memory + this ADR, but **NOT yet in `governance/policy/cedar/review.cedar`**. Until encoded mechanically there, an agent that disregards the rule cannot be caught at gate-time. Open task: encode this ADR's class boundaries in Cedar (or Cedar, when migrated).
- The "always-strict" list is hand-curated. Drift between this ADR and the actual gate behavior is a live risk. The renewal review (every 90 days) is the mitigation.

## References

- Triggering session: 2026-05-15 conversation between user, Claude (Opus 4.7), and Codex (gpt-5.5)
- User's authorization phrase: "C all at once keep building" (ratified option C from the prior turn's A/B/C question)
- Memory: `feedback_class_aware_self_approve` in `~/.claude/projects/-home-claude-claude-preflight/memory/`
- Related: `governance/AGENTS.md` "agent touches .gate-approve, not the user" line (this ADR refines that rule)
- Related: `feedback_implicit_action_gap` (the meta-failure mode that motivated firing the wave that exposed the gate ceremony)
- Open task: encode class boundaries in `governance/policy/cedar/review.cedar` (mechanically enforce; currently prose + memory + this ADR only)

## Renewal trigger

Review by 2026-06-14 (30 days from adoption). Questions for the review:

1. Has the class boundary been gamed? (Did agents move mutations into the additive class via delete-and-recreate?)
2. Have additive writes that should have been in the mutation class slipped through? (Did the agent treat a structurally-additive rule change as "additive" when it was load-bearing?)
3. Has the always-strict list grown? (What new strict-class files were added that need this ADR updated?)
4. Has Cedar encoding caught up? (Is the prose-only enforcement still all we have?)

If any answer is unfavorable, tighten the always-strict list, narrow the additive class, or accelerate the Cedar encoding.
