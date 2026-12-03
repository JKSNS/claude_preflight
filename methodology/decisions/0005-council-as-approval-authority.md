# 0005 - Council consensus as an approval authority for the policy gate

Status:    accepted
Date:      2026-05-26
Authors:   project
Reviewers: pending hook wiring for the council marker

> **Implementation status (2026-05-27, corrected after external audit):** the
> `.agent/.gate-approve-council` mechanism described below is **specified, not yet
> wired** - `hooks/pre-tool-policy-gate.sh` does not yet read the council marker.
> Until that hook branch lands, council-approval is enforced **behaviorally** (the
> doctrine + the recorded council artifact), not mechanically. The constitution
> "Approval authorities" clause is ratified; the hook wiring is a tracked follow-up.
> Sentences below that say the gate "verifies" / "is enforced in the hook" describe
> the intended mechanism, not current runtime.

## Context

The PreToolUse policy gate emits three verdicts: `allow`, `deny`, `require_approval`.
A `require_approval` verdict was satisfiable by exactly one authority - a human
`touch .agent/.gate-approve` (or the shell-global `PREFLIGHT_GATE_APPROVE=1`
fallback). ADR 0001 (class-aware self-approval) already removed the ceremony for
*additive scaffolding*, but left a gap one tier up: after the project's **council**
(`scripts/governance/council.sh` - multi-lens deliberation → anonymized peer review →
chairman synthesis, recorded under `governance/councils/<ts>/`) reaches consensus
on a **mutation-class** decision, the agent still had to stop and wait for a
redundant human touch on work the council had already deliberated. That is the
same ceremony ADR 0001 named, displaced from the scaffolding tier to the
deliberation tier.

A recorded council is a stronger approval signal than a bare self-touch: it is
multi-perspective, anonymized at the peer stage, and leaves an auditable artifact.
The decision is that a recorded council counts as an approval authority.

## Decision

A **completed council** is a valid approval authority for a `require_approval`
verdict, up to and including **mutation-class** changes (edits to existing
doctrine/scaffolding under `governance/`, `methodology/`, `scripts/`, `hooks/`,
`skills/`, `policy/` that are not strict-class).

"Completed council" is defined mechanically, not by assertion: a directory
`governance/councils/<ts>/` that contains a chairman synthesis
(`stage3-synthesis.md`). A council that was started but never concluded does not
qualify.

The agent records the authority with a one-shot marker that *names the council*:

```
echo governance/councils/<ts> > .agent/.gate-approve-council
# re-issue the gated call
```

The gate (`hooks/pre-tool-policy-gate.sh`) verifies the referenced directory and
its `stage3-synthesis.md` exist before honoring the marker, consumes the marker on
use (like the human marker), and logs the provenance (`via=council:<ts>`) to the
gate audit trail. An unbacked or stale marker is rejected and the call blocks as
if no approval were present.

### Boundaries (load-bearing - this is what keeps the rule non-contradictory)

Council consensus does **NOT** satisfy approval for:

1. **Strict-class** changes - `CONSTITUTION.md`, `AGENTS.md`, any `policy/*.rego`
   (including `review.rego`, the meta-rule), `~/.claude/settings.json`, lockfiles,
   `.git/`. These remain **human-only**, non-negotiable.
2. Any rule marked **`override: forbidden`**.

Why the boundary is not optional:

- **Constitution rule 7** - "Agents may propose amendments; agents may not ratify
  them." A council is agents. Letting it approve a strict-class change (the
  documents that *define* the rule-of-law and the gate) would be agents ratifying
  an amendment. Scoping council-approval to the `require_approval`/mutation tier
  keeps it a *peer of the human marker at that tier*, never a ratification of
  doctrine - so rule 7 stands unviolated.
- **Override clause** - `override: forbidden` rules "may not be bypassed by
  sub-agent delegation or self-approved waivers." A council *is* sub-agent
  delegation. Excluding forbidden-rules and strict-class from the council path is
  what prevents this ADR from contradicting that clause.
- **Self-caging** - the council is the agent's own deliberation. As of proposal 27
  it is single-model (all lenses dispatched to one model), and the council's own
  verdict down-weighted convergence as "a weaker signal." An agent that could
  convene its own council to rewrite the gate it runs under can weaken its own
  cage. The boundary is the thing that lets anyone rely on the gate at all.
- **Consistency with existing consensus** - the council's own proposal-27 verdict
  ruled "AGENTS.md spine (#2, strict-class → human-approved)." "Strict-class stays
  human" is what the council already decided; this ADR encodes it.

## Alternatives considered

- **A. Status quo (human-only at every gate)** - rejected: reintroduces the
  ceremony ADR 0001 eliminated, one tier up. After a recorded council deliberates a
  mutation, a redundant human touch adds latency with no decision value.
- **B. Council can approve anything, including strict-class** - rejected: circular
  self-caging; violates constitution rule 7 and the override clause; matches no
  prior consensus (the council itself routed AGENTS.md to a human). Re-openable
  only via a *genuine multi-model* council and a human-ratified constitution
  amendment - i.e. it is itself strict-class.
- **C. Council-approval bounded to the `require_approval`/mutation tier** - chosen.
  Removes the redundant ceremony and leaves the strict-class cage intact.

## Consequences

- **Positive** - recorded multi-perspective deliberation unblocks mutation-class
  work without a redundant human roundtrip; the marker names the council so every
  council-approved action is traceable to its verdict in the audit log; the
  mechanism is enforced in the hook, not by discipline.
- **Negative** - an agent could run a thin or pro-forma council and rubber-stamp a
  mutation. Bounded by: (a) the strict-class / forbidden-rule exclusion caps the
  blast radius; (b) the council artifact is recorded and human-auditable; (c) the
  real hardening is council *quality* - currently single-model; a real
  multi-model council would make the signal load-bearing. Tracked against the
  proposal-27 council-quality work.
- **Reversibility** - cheap. Delete the council-marker branch in the hook and this
  ADR; no data migration, no corpus to rebuild. Contrast ADR 0002 (engine
  collapse), which is expensive to reverse.

## References

- Decision date: 2026-05-26. Council consensus is accepted as an approval
  authority for mutation-class `require_approval` verdicts; strict-class stays
  human-only.
- Refines: `governance/templates/methodology-tree/decisions/0001-class-aware-self-approve.md`
  (class-aware self-approval - this ADR adds the council tier above mutation)
- Mechanism: `hooks/pre-tool-policy-gate.sh` (`.agent/.gate-approve-council`)
- Doctrine: `governance/templates/CONSTITUTION.md` (Approval authorities clause),
  rule 7 + Override clauses
- Council: `scripts/governance/council.sh`, artifacts under `governance/councils/`
- Memory: `feedback_class_aware_self_approve` (agent-context layer of the two-layer rule)
