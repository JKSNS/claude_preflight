# methodology/

Suggested architecture decision records for a governed agent setup. Ten ADRs in
`decisions/` record why this bundle is shaped the way it is. Treat them as a
**starting point and a benchmark**, not as doctrine you must keep verbatim.

## Why a folder like this exists

Agentic development loses rationale faster than it loses code. A model compacts
its context, a session ends, and the reason a choice was made evaporates while
the choice itself stays in the tree. The next agent then re-proposes something
already considered and rejected, or silently reverses a decision without knowing
it was one.

An ADR is one durable answer: one file per decision, with the alternatives that
were rejected and why. If a later reader (human or agent) asks "why is it done
this way," the answer should be here rather than in a lost conversation.

`scripts/governance/governance-check.sh` looks for `methodology/decisions/` (falling back to
`docs/decisions/` or `governance/decisions/`) and reports a finding when a project
has architectural surface - hooks, policy, a populated design spine - but no ADRs
at all. The check cares that *some* record exists; it does not require these ten.

## What is here

Only `decisions/`. The blank ADR template and the wider methodology tree
(`PRINCIPLES.md`, `PROTOCOLS.md`, `insights/`, `retrospectives/`) live in
`governance/templates/methodology-tree/`, which is what gets copied into an
adopting project. This folder is the reference set that shipped with the
bundle - a worked example, not the install payload.

| ADR | Decision | Status | Kind |
|---|---|---|---|
| 0001 | `governance-check.sh` keeps its bundle self-skip, but runs coherence checks on the bundle's own tree | accepted | technical |
| 0002 | Dual Cedar/OPA policy engine held in lockstep by a parity test | superseded by 0006 | technical (historical) |
| 0003 | graphify defaults to AST-only extraction; semantic (Ollama) extraction is opt-in | accepted | preference |
| 0004 | Enforcement is hooks + tests + self-test, not CI | accepted | preference |
| 0005 | A recorded council counts as an approval authority, up to mutation class; strict class stays human-only | accepted | preference |
| 0006 | Cedar is the sole policy engine; Rego/OPA purged | accepted | technical |
| 0007 | Any claim with a source of truth is pinned by an executable check, not by prose discipline | accepted | preference |
| 0008 | Shell danger detection moves from regex to a normalize-then-match lexer | accepted (direction) | technical |
| 0009 | The PreToolUse hook should delegate tool dispatch to `agent-gate.sh --from-tool-call` instead of keeping its own table | proposed | technical |
| 0010 | Gate integrity should come from uid separation, not from the agent choosing not to disable the gate | proposed | technical |

"Technical" means the system behaves incorrectly without it. "Preference" means
it is a suggested default an adopter can invert without breaking the gate.

## Using this as a starting point

Copy the template, not necessarily these ten:

```sh
cp governance/templates/methodology-tree/decisions/0000-template.md \
   methodology/decisions/0001-your-first-decision.md
```

`scripts/governance/governance-init.sh` sets that up for a new project. Keep, rewrite, or
delete any of the reference ADRs below to match the project you're
building. Preference ADRs (0003, 0004, 0005, 0007) are the easiest to invert:

- **0004 (no CI).** Add a workflow that runs `scripts/measure/self-test.sh` and the
  golden suites. Nothing in the bundle fights that. Note that
  `tests/ship_surface_drift.py` scans shipped files, so a workflow that installs
  a purged engine will be flagged.
- **0003 (AST-only graphify).** Enable the `ollama` feature and pick a model to
  turn semantic extraction back on. Cost is VRAM and time on every graph update.
- **0005 (council approval).** Require a human `touch .agent/.gate-approve` for
  every `require_approval` verdict instead. Costs latency; puts a human in every
  loop.
- **0007 (executable claim pinning).** Deleting `tests/claim_source_check.py` and
  `tests/ship_surface_drift.py` breaks nothing functional. You lose the guard
  that keeps documentation from drifting away from what the code does.

## Do adopters need this folder?

No. Delete `methodology/` from a copy and the bundle still runs; these are
reference decisions about the bundle itself, not configuration it reads at
runtime. What most projects want is their *own* `methodology/decisions/`, seeded
from the template above.

## Caveats

- **Records, not runtime state.** An ADR describes intent at its date. Three here
  are ahead of the code: 0005's council marker is specified but the hook does not
  yet read it, 0008's lexer is not live in `scripts/gate/cedar-eval.sh`, and 0009's
  hook delegation has not landed. Each gap is disclosed inside its own ADR. Read
  the code before trusting a status line.
- **0010 is unverified.** Privilege separation is proposed, default off, and its
  required tests have not been run. Until they are, gate integrity is behavioral.
- **Cross-tree number collision.** ADR 0005 refers to "ADR 0001 (class-aware
  self-approval)," which is `governance/templates/methodology-tree/decisions/0001`,
  not `decisions/0001` in this folder. The two trees number independently.
- **Superseded ADRs stay.** 0002 is wrong about the current engine on purpose.
  Deleting it would erase the record of how the thinking changed.
