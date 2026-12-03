# methodology/decisions/

Reference architecture decision records for this bundle: one file per decision,
0001 to 0010, each naming the alternatives that were rejected and why. Use them
as a **suggested benchmark and starting point** for your own decision log.

## Why a record like this

Rationale evaporates faster than code. A session compacts and the reason behind
a choice is gone while the choice itself stays in the tree, so the next agent
re-proposes something already declined. An ADR is the durable answer to "why is
it done this way."

New records use `governance/templates/methodology-tree/decisions/0000-template.md`.
Numbers are never reused; superseded records stay in place rather than being
deleted.

## The record

"Technical" means the system behaves incorrectly without the decision.
"Preference" means a suggested default an adopter can invert without breaking
the gate.

| # | Title | Status | Kind |
|---|---|---|---|
| 0001 | governance-check self-skips project checks but runs coherence on the bundle | accepted | technical |
| 0002 | Dual Cedar/OPA dispatcher with machine-enforced parity | superseded by 0006 | technical (historical) |
| 0003 | graphify defaults to AST-only, semantic extraction opt-in | accepted | preference |
| 0004 | Enforcement is hooks + tests + self-test, not CI | accepted | preference |
| 0005 | Council consensus as an approval authority, capped below strict class | accepted | preference |
| 0006 | Cedar is the sole policy engine, Rego/OPA purged | accepted | technical |
| 0007 | Claims with a source of truth are pinned by an executable check | accepted | preference |
| 0008 | Shell-AST / normalize-then-match tokenizer replacing regex-only detection | accepted (direction, implementation pending) | technical |
| 0009 | Hook delegates tool dispatch to `agent-gate.sh --from-tool-call` | proposed | technical |
| 0010 | Gate integrity from uid separation, not agent good behavior | proposed | technical |

## How to disagree

The four preference records are defaults, not requirements. Invert them when
they do not fit the project:

- **0004 (no CI)** is the clearest one to invert. Add a workflow running
  `scripts/measure/self-test.sh` and the golden suites; nothing in the bundle will fight
  you. One caveat: `tests/ship_surface_drift.py` scans shipped files, so a
  workflow that installs a purged engine gets flagged.
- **0003** is undone by enabling the `ollama` feature and choosing a model. The
  cost is VRAM and time on every graph update.
- **0005** reverses by requiring a human `touch .agent/.gate-approve` for every
  `require_approval` verdict. Costs latency, gains a human in every loop.
- **0007** reverses by deleting `tests/claim_source_check.py` and
  `tests/ship_surface_drift.py`. Nothing functional breaks; you lose the guard
  that stops docs drifting from the code.

## Do adopters need this?

No. These are reference decisions about the shipped bundle, not configuration it
reads. Delete the folder and the bundle still runs. What you likely want instead
is your own `methodology/decisions/` seeded from the template above, which
`scripts/governance/governance-init.sh` sets up.

Read the code before trusting a status line: 0005's council marker is specified
but the hook does not read it, 0008's lexer is not live in
`scripts/gate/cedar-eval.sh`, and 0009's delegation has not landed. Each gap is
disclosed inside its own ADR.
