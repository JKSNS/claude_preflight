# CONSTITUTION

Agent rule-of-law. Authoritative on what an agent may and may not do in this repo. Beats every other prose guidance on agent behavior.

Companion doc: `methodology/CONSTITUTION.md` states project intent (what the project is, mission, invariants, success metric). If the two ever conflict, this file wins on agent behavior; the methodology constitution wins on project intent.

## Authority

1. The constitution beats all other project guidance.
2. Golden rules and standards beat workflow preferences.
3. Executable gates (Cedar policy, hooks, tests) beat agent judgment.
4. Human-approved amendments beat prior constitution text.
5. Current repo state beats stale memory.
6. Task-specific scope can narrow defaults; broadening defaults requires an amendment.
7. Agents may propose amendments; agents may not ratify them.

## Order of authority across doctrine layers

When two doctrine layers appear to conflict, the higher-numbered layer cedes to the lower-numbered. This rule exists to prevent agents from cherry-picking the most convenient layer.

1. **`governance/CONSTITUTION.md`** (this file) - strict invariants on agent behavior; only changeable via amendment.
2. **`methodology/CONSTITUTION.md`** - project intent (mission, success metric, invariants for the whole project).
3. **`methodology/PRINCIPLES.md`** - load-bearing project beliefs.
4. **`methodology/PROTOCOLS.md`** - repeatable procedures.
5. **`methodology/decisions/` ADRs** - scoped overrides; later ADRs win in their declared scope only, never globally.
6. **`governance/templates/`** + skill `SKILL.md` docs - operational guidance and scaffolding defaults.
7. **`memory/active/`** - session-loaded context; lowest precedence prose, since it can be wrong about repo state.

When an agent must reconcile a conflict, cite the layer that won and the layer it overrode in the response. Source: codex review 2026-05-15 - flagged that without an explicit precedence rule, the proliferation of layers (Constitution + Principles + Protocols + ADRs + AGENTS + action-tiers + Continuation Contract) invites cherry-picking.

## Two-layer rule

A load-bearing rule must exist in at least two layers: human-readable doctrine and either agent context or runtime enforcement. A critical rule must exist in all three.

## Override clauses

A rule marked `override: forbidden` may not be bypassed by:

- autonomous loop or scheduled mode
- sub-agent delegation
- hooks, remote triggers, or MCP tool calls
- prior session assumptions or claimed urgency
- self-approved waivers

## Approval authorities

A `require_approval` gate verdict may be satisfied by either:

1. **A human** - `touch .agent/.gate-approve` (one-shot, read only in this project).
2. **A recorded council** - a completed council under `governance/councils/<ts>/`
   (one with a `stage3-synthesis.md` chairman verdict), named via the one-shot
   marker `.agent/.gate-approve-council`. Valid up to and including mutation-class.

Council consensus does NOT satisfy approval for strict-class changes
(`CONSTITUTION.md`, `AGENTS.md`, the policy engine (`policy/cedar/*`), `~/.claude/settings.json`,
lockfiles) or any rule marked `override: forbidden`. A council is sub-agent
deliberation; per rule 7 and the Override clauses above, those remain human-only.
See `methodology/decisions/0005`.

## Core invariants

> Replace this section with your project's invariants. Each invariant follows the form below.

```
### Invariant: <short name>

Statement: <one sentence in plain language>
Why:       <reason this matters>
Source:    <user mandate | incident | external requirement>
Enforced:  <policy/cedar/<file>.cedar | scripts/<file>.sh | manual review>
Override:  forbidden | requires-amendment | informational
```

## Amendments

Amendments live in `governance/amendments/`. Each is a numbered, dated proposal containing the change, rationale, scope, and the policy or doc updates required to enact it. See `GOVERNANCE.md` for the lifecycle.
