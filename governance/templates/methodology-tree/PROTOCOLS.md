# PROTOCOLS

Procedures for recurring situations. Each protocol answers *how* a specific kind of work is done in this project. Distinct from principles (which are the why) and invariants (which are non-negotiable properties) - protocols are repeatable steps the team has agreed on.

A protocol earns its place only if the situation occurs more than once and the steps are non-obvious. Single-event procedures live in `decisions/` as ADRs.

## Format

```
### <short name>

Trigger:      <when this protocol fires - the observable condition>
Steps:        <numbered list - small enough that each step is verifiable>
Verification: <how the agent or human confirms the protocol was followed>
Owner:        <human or role responsible for keeping this protocol current>
```

## Starter protocols

### Before drafting doctrine

Trigger:      An agent is about to add or substantially edit `methodology/CONSTITUTION.md`, `methodology/PRINCIPLES.md`, `governance/CONSTITUTION.md`, `governance/AGENTS.md`, or `governance/ANTI_PATTERNS.md`.
Steps:
  1. Run `./scripts/governance/project-ingest.sh` and read all of `.agent/project-ingest.md`.
  2. Open every source file the ingest references - `CLAUDE.md`, every doc under `docs/`, every memory entry.
  3. Produce the synthesis answers required at the bottom of the ingest report.
  4. Only then propose content. Show the proposed change to the human before applying it.
Verification: The change references the ingest run by date or commit hash in its commit message or PR description.
Owner:        Project owner.

### The Continuation Contract

Per Codex's review of the implicit-action gap proposal, agents close out non-trivial work by emitting a six-field contract rather than declaring a typed task class. The contract makes the agent's stop decision auditable in the same turn the work lands.

Trigger:      An agent is about to report a non-trivial unit of work as done. Non-trivial means any of: more than one tool call, a policy gate fired, doctrine was touched, or external state changed.
Steps:
  1. **Goal:** State the goal in the user's terms, not the agent's restatement of its own plan. If the goal drifted mid-task, name the drift. Theater: "complete the user's request." Load-bearing: "add the Continuation Contract to PROTOCOLS.md and AGENTS.md per Codex's spec."
  2. **Evidence gathered:** Cite artifacts produced or read this turn - file paths with line ranges, command outputs, diffs. Theater: "I reviewed the files." Load-bearing: "Read PROTOCOLS.md L20-71; confirmed Vendor-in commit is the current tail entry."
  3. **Next warranted action:** Name the action the evidence implies, before considering whether to take it. If none, say "none" and justify. Theater: "continue as needed." Load-bearing: "regenerate `.agent/context-packs/current.md` so the new protocol enters session-start reads."
  4. **Did I take it? If not, why not?** Answer literally yes or no. If no, the reason must be a concrete blocker (out of scope, requires approval, missing input) - not "the user did not ask." Skipping warranted actions silently is the failure this field exists to catch.
  5. **Stop condition met:** Name the explicit condition that says the work is done - a passing check, a present file, an acknowledged handoff. Theater: "task complete." Load-bearing: "both files re-read post-edit; new blocks present at expected positions."
  6. **Residual risks / handoff:** What could still be wrong, what the next agent or human needs to know, what was deferred. "None" is allowed only when the agent has actively considered and ruled out each category.
Verification: The six-field contract appears verbatim in the agent's final response on any non-trivial completion. The mechanical Stop hook (separate workstream) refuses turn closure when the contract is absent or any field is empty.
Owner:        Every agent.

**Trivial-task fast path.** A task is trivial when *all* of the following hold: a single tool call, no policy gate fires, no doctrine file is touched, no external state changes. Trivial tasks collapse the contract to one line: `Contract: trivial - <action> done.` This exists so the contract does not slow read-only lookups, single-line edits to scratch files, or status checks. If any one trivial criterion fails, the full six-field contract is required.

### Before merging to main

Trigger:      A change is staged for merge into the protected branch.
Steps:
  1. Confirm the change has a stated goal and acceptance criteria.
  2. Confirm tests intended to cover the change were run, and report what was not run.
  3. Confirm the reviewer agent (or human) is not the author agent.
  4. Confirm `policy-map.md` is updated if the change introduces or modifies a binding rule.
  5. Update `WORKING_ON.md` and `STATUS.md` to reflect the new state.
Verification: `./scripts/governance/governance-check.sh` exits zero. `governance/policy/cedar/review.cedar` allows the merge.
Owner:        Reviewer.

### After incident

Trigger:      A failure occurred in production, an invariant was violated, or a recurring durable instruction had to be issued by the human.
Steps:
  1. Capture the incident in `methodology/insights/<YYYY-MM-DD>-<slug>.md` with context, decision, alternatives considered, what was learned.
  2. If an invariant was violated, propose an amendment under `governance/amendments/`.
  3. If a new failure mode was discovered, add an entry to `governance/ANTI_PATTERNS.md` with provenance.
  4. If a binding rule should be enforced, add a row to `governance/policy-map.md` and propose the policy.
  5. Append a one-line summary to `OPERATOR_QUEUE.md` so the human owner can see and acknowledge.
Verification: The incident appears in `insights/`, the amendment (if any) is opened, and the next session-start read picks up the new doctrine.
Owner:        On-call agent or whoever closed the incident.

### Second person to read this

Trigger:      The agent is about to ship a doc, commit message, ADR, status note, PR description, or other artifact that a future agent or human will read cold.
Steps:
  1. Re-read the artifact as someone who was not in the conversation. Strip the session context you carry in your head and read only what's on the page.
  2. Verify: would a competent stranger know what changed, why, what was decided vs deferred, and where to look next? If any of those is implicit, name it.
  3. Cite `file:line` for every load-bearing claim. "I updated X" without a path is not citable.
  4. Cut throat-clearing, restate-the-obvious sentences, and "Note:" / "Important:" filler. If a paragraph doesn't earn its tokens, delete it.
  5. Per the Continuation Contract's `Residual risks` field: list the things the next reader needs to know that the artifact doesn't make obvious.
Verification: A pass on this protocol is implicit in the Continuation Contract's doneness gate - an artifact that fails the second-person test fails the contract. The Stop hook can't structurally enforce this (it's a semantic check, not a syntactic one); the enforcement is reviewer review.
Owner:        Author agent. The reviewer's first question on any non-trivial artifact is "would I understand this cold?"

### Vendor-in commit

Trigger:      A commit adds files under `vendor/`, `third_party/`, `upstream/`, `vendored/`, or any equivalent staging path; or any external code, tool, snippet, dataset, or capability is being pulled in-tree.
Steps:
  1. Run `/codex:intake <source-url-or-pitch>` to produce the intake record (provenance, source / supply-chain checks, sandbox validation). Refuse if the intake returns `reject`.
  2. Open the proposed `UPSTREAM.md` entry inline. Fill the METHODOLOGY five-question schema accurately:
       1. What story does this tool tell?
       2. What sequence does it embed?
       3. What conditions / triggers does it encode?
       4. Adopt-as-is / improve / contribute - which?
       5. What changes in our `methodology/` tree as a result?
  3. Update the affected `methodology/` docs first (`PRINCIPLES.md`, `PROTOCOLS.md`, `decisions/`, `retrospectives/`) - the doctrine change lands in the same commit as the vendor-in, never split across commits.
  4. Append the entry to `UPSTREAM.md` under today's day header, newest at top within the day.
  5. Set a renewal trigger and an explicit expiry date - never "indefinite." Default expiry is 90 days from today.
  6. Refuse pre-compiled binaries at the gate. A binary intake requires a sixth heading `**Binary justification**` with the human's signed-off rationale.
Verification: `governance/policy/cedar/upstream.cedar` (when present) refuses the commit otherwise. `./scripts/governance/governance-check.sh` lists any vendor-path additions without matching `UPSTREAM.md` entries as failures.
Owner:        Author agent + reviewer human (independence rule per `governance/policy/cedar/review.cedar`).

### Wave lifecycle (plan → scope → research → test → audit → devil → council → ship)

Trigger:      Any task labeled P0 / P1 / non-trivial. Trivial single-line / typo / mechanical fixes use the fast-path and skip this entirely.
Steps:
  1. **Plan**: write the goal in the user's terms. Identify what changes vs what stays.
  2. **Scope**: declare the minimum-viable shape. State explicitly what is OUT of scope.
  3. **Research**: read existing patterns. Don't reinvent. Pair with codex if the design choice is non-obvious.
  4. **Test**: write the test (or identify the existing one) BEFORE the change per [[evidence-bounded-change]].
  5. **Audit**: post-change, verify all existing test suites still pass. Run `golden_shell.py` + `golden_filesystem.py` (and `cedar_live.py`) if policy changed.
  6. **Devil's advocate**: ask "what's the strongest argument this is wrong?" If you can't answer, fire codex.
  7. **Council** (only for high-impact / architectural): fire 2-3 perspectives (codex + adversarial-twin + outsider). Skip for routine work - codex calls always-on council "token theater."
  8. **Ship**: COMPLETED.md receipt with What / Why / Artifacts. Mark task done.
Verification: Continuation Contract emitted at end; receipt landed; greens still green.
Owner:        Author agent. Reviewer (codex or human) is independent per [[governance/policy/cedar/review.cedar]].

This protocol is descriptive of what we've been running ad-hoc; this entry just makes it citable. Not every step fires every time - the trigger is task non-triviality. The full sequence prevents the failure mode "shipped a change with no test, no review, no receipt." Skip steps deliberately, not by drift.
