# Universal AI-Engineering Patterns

Distilled from prior-project notes. Every pattern below applies to any project: it would benefit any non-trivial AI-engineering effort. Each pattern lists the rule, the failure mode it prevents, and where it should live in `claude_preflight`.

Categories are ordered by impact, highest first, and so are the patterns within each category.

---

## 1. Methodology layer (highest impact)

The single highest-ROI category. Encode the system's "how" outside of code so models, tools, and operators can change without losing the edge.

| # | Rule | Why | Encode as |
|---|---|---|---|
| 1.1 | Schemas + detectors + counters beat free-form judgment. The LLM executes a typed flow; it does not author it. | Models change; methodologies persist. Free-form judgment is unreproducible. | Constitution rule + skill scaffolding |
| 1.2 | Methodology lives in its own tree, separate from `src/`. Code IMPLEMENTS the methodology. | Mixing the two means refactors silently mutate doctrine. | Repo layout convention (`governance/`, `methodology/`) - doc-only |
| 1.3 | Reference methodology by stable ID, not filesystem path. | Survives renames and tool churn. | Convention enforced by lint hook |
| 1.4 | Order of preference for any new rule: constitutional rule > policy engine > judgment input > playbook > script. Scripts only earn a seat if they enforce a rule, reduce per-cycle work, or persist state. | Scripts disguised as rules drift; rules in the rule layer don't. | Constitution amendment + PR-time check |
| 1.5 | Cap agent-context files at ~150 lines. | Beyond that, task success degrades empirically. | Pre-commit hook + lint warning |

## 2. Code-enforced gates

Rules that depend on AI compliance are unreliable. Rules enforced by mechanisms outside the AI's control hold.

| # | Rule | Why | Encode as |
|---|---|---|---|
| 2.1 | Default-deny + explicit allowlist for every action class. Unknown action = denied. | Default-allow is unbounded; allowlist forces evidence per action. | Cedar policy (`default allow := false`) |
| 2.2 | Every quantitative or factual claim must attach immutable evidence at the code level. No evidence = refuse to assert. | Trust collapses the first time an unverified claim is wrong. | Hook: block emission of claim artifacts without evidence pointer |
| 2.3 | Test infrastructure must be hermetically isolated from production state. | A single bleed pollutes the source of truth and corrupts every later decision. | Hook: env-flag required for any script touching production paths; CI test for the flag |
| 2.4 | Pre-commit hooks block doc/code that cites a result without the gate badge it requires. | Prose rules failed; code gates fire even when the AI rationalizes. | Pre-commit hook |

## 3. Adversarial review (multi-AI / multi-pass)

Independent second opinions catch what one chain of thought misses. Non-optional, not a politeness.

| # | Rule | Why | Encode as |
|---|---|---|---|
| 3.1 | Build the attack battery BEFORE the result. Any quantitative claim earns its place by surviving pre-defined attacks. | Post-hoc attacks are biased toward the result. | Skill: `audit-battery` invoked by gate |
| 3.2 | A second model reviews every non-trivial change. Round 1 propose, round 2 critique, round 3 integrate; iterate to green. | Same wall-clock, multiple-x fewer bugs landed. | Slash command + CI step |
| 3.3 | Multi-engine ensemble with overlapping coverage. Both flag = high confidence; disagreement = adversarial-judge case. Generalize to N engines from line 1, never hard-code 2. | Independent engines produce uncorrelated false negatives. | Skill scaffolding |
| 3.4 | Sibling-sweep on every fix: grep the PATTERN across the tree, not the symbol. | Rename-resistant search; pattern bugs cluster. | Slash command + post-fix hook |
| 3.5 | Variant analysis after every fix: scan nearby for similar before moving on. | Bug clusters are the highest-ROI work in the session. | Skill |

## 4. Constitutional governance

Long-lived projects need a "who we are" doctrine that the AI cannot quietly weaken.

| # | Rule | Why | Encode as |
|---|---|---|---|
| 4.1 | Numbered amendments with explicit override clauses on every P0. | Prevents drift via reframing or context injection. | Constitution document |
| 4.2 | Meta-circularity protection: changes to the governance layer require human-authored commits. | Otherwise the AI degrades its own constraints over time. | CODEOWNERS + branch protection on `governance/` |
| 4.3 | One canonical source of truth per domain. When sources disagree, the winner is named BEFORE the dispute. | Document discrepancies; never fabricate consensus. | Constitution rule + registry doc |

## 5. Reasoning + iteration loops

How the AI thinks per-cycle.

| # | Rule | Why | Encode as |
|---|---|---|---|
| 5.1 | Pre-output self-audit checklist before any non-trivial claim. | Self-correction beats user-correction. | Skill / output hook |
| 5.2 | Detect-name-correct-proceed mid-composition. | Visible self-correction preserves trust; post-hoc apology erodes it. | Behavior rule in constitution |
| 5.3 | Many short trajectories beat one long. | Shorter loops let you re-anchor on ground truth. | Skill default + agent prompt convention |
| 5.4 | Scenario-evolve, not lookup. Build for THIS scenario, fire one variant, observe, evolve. | A stock library applied blindly underperforms an evolved one. | Skill |
| 5.5 | Stop conditions as rates, not absolute counts. | Absolute counts trip too early on slow systems and too late on fast. | Skill / policy convention |

## 6. Operator + human-in-loop

| # | Rule | Why | Encode as |
|---|---|---|---|
| 6.1 | Treat operator skepticism as Bayesian evidence the current path is wrong. | Operator skepticism repeatedly precedes a real correction. | Constitution rule |
| 6.2 | When the system needs a human (install, refresh creds, plug in hardware), raise a structured `OperatorRequiredError` and write a row to a known queue file. | Silent failure compounds; structured surfacing gets resolved. | Skill + error class convention |
| 6.3 | Pre-launch smoke test that refuses on stale state. | Surfaces ops gotchas before they cost a session. | Hook + slash command |
| 6.4 | Asking has a cost: spend up to a minute on read-only investigation before asking. | Most "questions" are answerable from the repo. | Behavior rule |

## 7. Memory + persistence

| # | Rule | Why | Encode as |
|---|---|---|---|
| 7.1 | Typed memory by purpose (user / feedback / project / reference). | Different types have different retention and load rules. | Memory schema + skill |
| 7.2 | Index is not memory. Load index always, load entries on demand. | Keeps context budget free; preserves searchability. | Memory layout convention |
| 7.3 | Save what's surprising; skip what's grep-able. | The point of memory is non-recoverable knowledge. | Memory write policy + hook |
| 7.4 | `[[wikilink]]`-style cross-references between memory entries. | Cheap graph structure beats reorganization. | Memory format convention |

## 8. Observability + truth

| # | Rule | Why | Encode as |
|---|---|---|---|
| 8.1 | One canonical truth source per domain. Diagnostics and side-channels are never the source. | Polluted side-channels become "ground truth" by accident. | Registry doc + lint check |
| 8.2 | Per-cycle compact structured output during long-running tasks. | Silent observation erodes trust; visible loops keep the operator oriented. | Skill / agent prompt convention |

## 9. Long-running task discipline

| # | Rule | Why | Encode as |
|---|---|---|---|
| 9.1 | Any task whose wall-clock can exceed an hour ships with checkpoints + resume + signal handlers from line 1. | Built in after a 6-hour loss is built in too late. | Skill template + scaffolding |
| 9.2 | Update-then-restart. After any fix to a running process, restart it. | Otherwise you debug the OLD bug. | Behavior rule + post-edit hook |

## 10. Workflow rigor

| # | Rule | Why | Encode as |
|---|---|---|---|
| 10.1 | Pre-landing checklist tied to artifact class. | "Be thorough" doesn't generalize; per-class sweeps do. | Skill + pre-commit hook |
| 10.2 | Fix-when-found. Mid-session gaps get audited and fixed mid-session, not deferred. | "I'll fix that later" is how soft spots compound. | Behavior rule |
| 10.3 | Two-branch architecture when modes diverge. | Branches are cheap; mode-confusion is expensive. | Repo convention + constitution rule |

## 11. External tools and services

| # | Rule | Why | Encode as |
|---|---|---|---|
| 11.1 | Fork-integrate-expand. External work gets a private mirror, ensemble integration, and scheduled sync. | Upstream churn breaks you on their schedule, not yours. | Skill + cron sync |
| 11.2 | Codename hygiene: pick one coherent naming scheme and stick to it. | Lets external collisions surface immediately. | Repo convention |

## 12. Cost discipline

| # | Rule | Why | Encode as |
|---|---|---|---|
| 12.1 | Direct mode (LLM-without-API) when an automated agent would burn API budget. | Avoids API spend for high-volume, low-cadence loops. | Skill + framework |

## 13. Race-resilient ops

| # | Rule | Why | Encode as |
|---|---|---|---|
| 13.1 | Heartbeat-driven liveness uses generation-incrementing JSON, 2-strike confirmation, atomic file writes, and a multi-branch state machine. | Slow-fast-slow oscillation and clock skew break naive heartbeats. | Skill template |

## 14. Communication

| # | Rule | Why | Encode as |
|---|---|---|---|
| 14.1 | 1-2 sentence end-of-turn summary: what changed, what's next, nothing else. | Long summaries dilute the signal. | Behavior rule |
| 14.2 | Brief update at key moments, silent otherwise. | Noise erodes the operator's filter. | Behavior rule |

## 15. Build-time discipline

| # | Rule | Why | Encode as |
|---|---|---|---|
| 15.1 | No features beyond what the task requires. | Speculative scope is the most common source of regression. | Constitution rule + review checklist |
| 15.2 | No error handling for impossible scenarios. | Phantom branches hide real bugs. | Review rule |
| 15.3 | Default to no comments unless WHY is non-obvious. | Comments rot; code doesn't. | Style rule |
| 15.4 | Commit as you ship; push after every commit. | Local-only work is invisible work. | Git workflow + post-commit hook |

## 16. Beliefs that shape choices

| # | Rule | Why | Encode as |
|---|---|---|---|
| 16.1 | Scaffold beats model. The scaffold extracts far more from the same weights. | Misallocated effort goes to model selection when it should go to scaffolding. | Doc-only / north-star statement |
| 16.2 | Frameworks beat models, but minimal beats heavy. Context rot is real. | Heavy frameworks blow context budget; minimal ones compound. | Doc-only + 150-line cap (1.5) |

## Meta-pattern

Methodology IS the alpha; the model is the executor. Every pattern above orbits one move: lift the rule out of the AI's prose-judgment layer and into a layer the AI cannot quietly weaken - code, policy, schema, hook, constitution. Once that lift happens, any model can execute the flow, every failure is diagnosable to a specific gate, the edge is reproducible across operator and model turnover, and memory + governance compound. If you ship one pattern to a new project, ship "build the gate in code, not in prose." Everything else is a consequence.
