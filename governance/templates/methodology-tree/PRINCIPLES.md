# PRINCIPLES

Load-bearing project beliefs. The values an agent should cite when justifying a non-obvious choice. Distinct from invariants (which must hold) and protocols (which must be followed) - principles are the *why* behind both.

## Format

Each principle has the same shape so it is easy to cite:

```
### <short name>

Statement:         <one line - the principle itself>
Why:               <two or three lines - what failure mode it prevents,
                    what good outcome it produces>
Citation pattern:  <one line - how a commit message, doc, or status note
                    references this principle: e.g. "per [[principle-name]]">
```

A principle is worth keeping only if it has been cited at least once outside this file within thirty days of being added. Uncited principles are decoration; remove them on the next review.

## Starter principles

### edit-not-rewrite

Statement:         When modifying an existing file, edit the relevant block; do not rewrite the file from scratch.
Why:               Wholesale rewrites silently drop unrelated edits, comments, and history that the rewriter did not load into context. The diff hides the loss.
Citation pattern:  per [[edit-not-rewrite]]

### evidence-over-claim

Statement:         A change is not done until the evidence that it works has been produced and recorded.
Why:               Claimed completion that is not backed by an artifact (passing test, exercised feature, verified output) decays into rework. The cost of producing the evidence is always lower than the cost of debugging a false "done."
Citation pattern:  per [[evidence-over-claim]]

### narrow-scope

Statement:         A change touches only what its goal requires. Adjacent cleanup is a separate change.
Why:               Mixed-scope changes are unreviewable, hard to revert, and hide regressions in the noise of unrelated edits. Discipline at the scope boundary is what makes a project legible to its future self.
Citation pattern:  per [[narrow-scope]]

### Agency boundaries

Statement:         Continue acting automatically when an action is reversible, low-risk, and stays within the project's declared scope. Ask before continuing when the action is irreversible, costly, external, or policy-sensitive.
Why:               Under-action and over-action are dual failure modes; without a declared permission model, fixing one creates the other. A reversibility tier per proposed action lets the agent self-classify before it acts, so consent is requested where it matters and not where it would only add friction.
Citation pattern:  per [[agency-boundaries]] - methodology://principles/agency-boundaries
Source:            Codex review, 2026-05-15 implicit-action-gap discussion.

Tier definitions live at `.agent/action-tiers.yaml`; principles cite tiers, not specific examples. Pairs with the Continuation Contract: each "Next warranted action" declares its tier, and the contract uses the tier table to decide auto-continue vs pause-for-consent.

### persistence-over-blocked

Statement:         Never declare a task "blocked" until you have exhausted every install / bootstrap / workaround path. "Tool not installed" is "install the tool," not blocked.
Why:               Defaulting to "blocked" at the first missing dependency is the failure mode of an agent that defers instead of acts. The user wants a human-like collaborator that makes things happen - install the toolchain, build from source, load deferred tools, try the bypass. Only when the agent has *literally no available next action* (e.g., needs a credential only the human has) is "blocked" accurate.
Citation pattern:  per [[persistence-over-blocked]] - methodology://principles/persistence-over-blocked
Source:            Direct user feedback, 2026-05-15 session - flagged twice in one session as a meta-failure mode (gate cascade defer + Cedar CLI defer).

Concretely: before writing "blocked," "pending," "needs user action," or "deferred," check that you have (1) tried at least three distinct approaches, (2) tried installing what is missing, (3) tried every deferred tool the runtime exposes, (4) tried every documented workaround. If any answer is no, do that thing first. Pairs with the Continuation Contract - the `Did I take it? If not, why not?` field must cite a concrete blocker, not laziness.

**Boundary with `agency-boundaries`:** persistence applies to dependencies the agent can resolve itself (install a missing CLI, build a binary from source, load a deferred tool, retry with different flags, exit-and-re-enter a worktree to clear state). Persistence does NOT override the action-tier permission model - irreversible / costly / external / policy-sensitive actions still require explicit human consent regardless of how persistent the agent has been. *Persistent execution of low-tier actions* is the goal; *persistent execution of high-tier actions without consent* is the failure mode `agency-boundaries` exists to prevent. Source: codex review 2026-05-15 - flagged the tension between this principle and the action-tier model.

### clarify-before-assume

Statement:         Before acting on an assumption, classify it. Tier 1 (procedural prerequisites with one obvious answer): assume and proceed. Tier 2 (reasonable judgment calls): assume but FLAG the assumption in your output so the user can correct. Tier 3 (architectural decisions / direction shifts / scope-shaping calls): surface the ambiguity, propose 2-3 options with tradeoffs, get explicit confirmation from the user and/or codex before continuing.
Why:               Asymmetry. Asking costs 30 seconds; un-doing wrong-direction work costs days. Wrong architectural assumptions compound - one bad call cascades into every downstream decision. The user named this failure mode directly: "one wrong assumption and it's over."
Citation pattern:  per [[clarify-before-assume]] - methodology://principles/clarify-before-assume
Source:            Direct user feedback, 2026-05-16. Pairs with [[agency-boundaries]] (gates irreversible ACTIONS); this principle gates irrevocable INTERPRETATIONS. Distinct from [[persistence-over-blocked]] (resolvable dependencies vs unresolvable ambiguities).

Concretely:
- Tier 1: "scan a network → need a map" or "to write a test → need a test runner." Assume; proceed.
- Tier 2: "user probably wants TDD here." Assume; state assumption in response: "Assuming TDD for the new feature; say if you want spike-first."
- Tier 3: "Postgres or DynamoDB?" / "rebuild auth or patch?" / "should this go under skills/ or hooks/?" Surface ambiguity. Propose options. Get confirmation. For technical (not preference-based) tier-3 calls, fire codex pair-review in parallel.

Failure mode this exists to prevent: barreling forward on a guess. Failure mode this must NOT introduce: asking permission for trivial things (use Tier 1/2). The trigger is value-of-being-wrong, not avoiding-action.

**Boundary with Continuation Contract**: the contract's "Next warranted action" field should declare the tier of the action. Tier-3 actions without explicit user/codex confirmation default to "no - surface for direction," not "yes - proceed."

### evidence-bounded change

Statement:         Before changing behavior, define the invariant being protected and the evidence that will prove the change worked.
Why:               Most engineering best-practice (TDD, experiments, regression thinking, pre-merge discipline) is downstream of this one rule. Without it, changes are vibes - the model writes code that "feels right" and hopes the tests catch the rest. With it, every change is bracketed by what shouldn't break and what will demonstrate success. The model already has the underlying knowledge; this rule is the trigger that fires it under pressure / post-compact.
Citation pattern:  per [[evidence-bounded-change]] - methodology://principles/evidence-bounded-change
Source:            Codex 2026-05-16, responding to "how much gold-tier practice should we explicitly encode." Codex: "That one line activates TDD, experiment design, regression thinking, and pre-merge discipline." Claude+Codex consensus accepted same turn.

Concretely: for behavioral changes, the workflow is (1) name the invariant, (2) write or identify the failing test that proves the invariant matters, (3) make the change, (4) verify the test passes. For mechanical changes (renames, formatters, vendor bumps), this principle does not apply - there is no behavior change to bracket. For experiments, "evidence that will prove the change worked" is the hypothesis + null + measurement + threshold stated up front.

**Boundary with `narrow-scope`**: evidence-bounded-change asks "what proves THIS change worked"; narrow-scope asks "what else are you about to touch that isn't part of this change." Pair: declare the invariant narrowly, define the evidence narrowly, do the change narrowly.

**Implementation**: invocation triggers live at `scripts/session/compile-session-start.sh` Section 2b - meta-trigger first, then 14 specific triggers (TDD invocation, experiment design, bisect over guess, smallest reproducer, counter-example test, surface-area minimization, time-box spikes, pre-merge invariant, alignment check, assumption-stating, observed-over-intent, preserve-failing-signal, residual-risk-on-test-skip, no-silent-scope-widening). `tests/amnesia_regression.py` asserts the section is present + non-degenerate.

### compaction-as-injection

Statement:         Every context compaction must produce a SHARPER post-compact agent than the pre-compact one - never a duller one. Compaction is a RESET INJECTION, not decay.
Why:               The default failure mode of long-running sessions is gradual decline - context bleeds out, recently-learned doctrine fades, mid-task work loses provenance, and the agent ends weaker than it started. The user's stated requirement is the inverse: effectiveness must INCREASE over time as the project grows. This requires treating compaction as the moment to *upgrade* the agent's loaded state - re-inject the methodology-genome bundle, refresh the active-state snapshot, surface what was learned mid-session, and load any new doctrine added since the last bundle compilation.
Citation pattern:  per [[compaction-as-injection]] - methodology://principles/compaction-as-injection
Source:            Direct user feedback, 2026-05-16 session: "every compaction should just be a reset injection... hyper effective continuation... we want the increase of effectiveness over time."

Concretely: the SESSION_START methodology-genome bundle (`scripts/session/compile-session-start.sh`, injected by `hooks/session-start-prime.sh`) is the load-bearing implementation. Acceptance test: after a fresh post-compact agent loads ONLY the bundle, it must be able to identify (1) the highest-priority next action and (2) any binding doctrine that constrains that action, with no further reading required. The `tests/amnesia_regression.py` test (17 structural checks) pins this. If any bundle change reduces post-compact recovery quality, the bundle has failed its core purpose - revert and redesign.

**Boundary with token economy**: the bundle is token-budgeted (target ~12K, hard cap ~15K). Sharper does not mean larger. Every section earns its tokens; sections that don't reliably contribute to next-action recovery are cut, not padded. The amnesia regression test exists specifically to catch the case where a bundle grew tokens without growing sharpness.

> Add yours here.
