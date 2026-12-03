# docs/

The project's written record: one design spine, one evidence ledger, one unimplemented
security design, two benchmark write-ups, and five reference manuals.

## Why this folder exists

Three different jobs get confused with each other in most repos, so they are kept apart here:

- **The spine** (`ARCHITECTURE.md`) says how the system is put together and what must stay
  true. It is the thing the anti-forgetting bundle re-injects at every session start, so it
  is load-bearing code, not documentation garnish.
- **The evidence** (`EVIDENCE.md`) says what was measured, with the command that reproduces
  it. It exists so a reader does not have to trust the README.
- **The reference material** (`COMMANDS.md`, `HOOKS.md`, `SKILLS.md`, `PORTABILITY.md`,
  `PROJECT-MAINTENANCE.md`) is lookup material for operating the thing. No claims live here.

Behavior rules do **not** live in this folder. Those are `AGENTS.md` and
`governance/templates/CONSTITUTION.md` at the repo root. If a doc here disagrees with those,
those win.

## Start here

Read `EVIDENCE.md` first. It is the most important file in the repo and it is where the
project's claims are checked against what came back. Then `ARCHITECTURE.md` if you
want to understand the system, or `COMMANDS.md` if you just want to drive it.

## Files

| File | What it is | Read it when |
|---|---|---|
| `EVIDENCE.md` | Claim ledger: 14 claims, the command that measures each, the result, and its status. Includes the mistakes the process caught in itself and a 2026-08-03 adversarial sweep that found 86 of 120 attack forms returning allow. | Before believing anything the README says |
| `ARCHITECTURE.md` | Subsystem-level design spine with Mermaid diagrams for the gate flow, the anti-forgetting loop, and the ratify lifecycle. Deliberately not per-file. | Reasoning about structure, or before landing a feature |
| `PRIVILEGE_SEPARATION.md` | Design for making gate integrity an OS property instead of a behavioral one. Companion to ADR 0010. **Design only, not implemented.** | Evaluating how much the gate guarantees |
| `benchmark-coherence.md` | The anti-forgetting benchmark. Result: the re-injected bundle scored 70% against 100% for an agent that still had the repo on disk. | Judging the coherence claim |
| `benchmark-injection-ab.md` | Indirect prompt-injection A/B, gated vs un-gated. Result: 0/3 vs 0/3, delta zero. | Judging the "scaffold > model" thesis |
| `COMMANDS.md` | Every shell command grouped by job. | Looking something up |
| `HOOKS.md` | All 11 hooks: trigger, effect, and how to opt out of each. | Turning something off |
| `SKILLS.md` | The slash skills (`/preflight`, `/goal`, `/graphify`, `/govern`). | Using the Claude Code surface |
| `PORTABILITY.md` | What ports to opencode / Codex / Cursor as plain files versus what needs an adapter shim. | Running this outside Claude Code |
| `PROJECT-MAINTENANCE.md` | Per-session, weekly, monthly, quarterly maintenance cadence. | Deciding when to run the refresh loop |
| `coherence-layer.md` | Case study of how the coherence feature was designed and validated, written the day it shipped. | Historical interest only |

## The negative results are deliberate

`benchmark-coherence.md` and `benchmark-injection-ab.md` both report results **against** the
project. That is on purpose and they are not being kept quiet: both are summarized in
`EVIDENCE.md` at the same volume as the positive results, and the README's claims were
narrowed to match. If you are auditing this project, these two files plus §6 and §7 of
`EVIDENCE.md` are the fastest route to its real limits.

## Do you need this folder?

If you adopt the bundle into your own project, most of it is optional:

- **Keep `ARCHITECTURE.md`.** `scripts/session/compile-session-start.sh` reads it and
  `governance-check.sh` fails when the design spine is missing or still carries template
  placeholder text. Delete it and the coherence layer has nothing to re-inject. Your copy
  should describe *your* system, not this one - `preflight-feature.sh coherence` scaffolds a
  blank template for that.
- **The rest can go.** `EVIDENCE.md` and the two benchmark write-ups describe this repo's
  measurements, not yours. The reference manuals are useful while learning the commands and
  dead weight afterwards. Nothing executable reads them. Deleting them breaks links in the
  root `README.md` and nothing else.

## Caveats

- **Some numbers here are stale.** `ARCHITECTURE.md` says 21 self-test suites where
  `EVIDENCE.md` says 22; `PRIVILEGE_SEPARATION.md` cites 224 pinned policy cases against the
  current 260; `coherence-layer.md` reports an 11-suite self-test and four ADRs when there
  are now ten. `EVIDENCE.md` is the freshest and is guarded by the `claim_source_check`
  suite; the reference docs are not, and were last substantially revised on 2026-07-23.
- **`coherence-layer.md` is superseded.** It is a dated write-up of a shipped feature, kept
  as a record of method. `ARCHITECTURE.md` is the current description.
- **`PRIVILEGE_SEPARATION.md` describes something that does not exist yet.** Its `--apply`
  path has never been executed. Until it is, gate integrity is behavioral, and the test
  suite fails the build if any doc claims otherwise.
- **`PROJECT-MAINTENANCE.md` is a personal preference, not a technical requirement.** The
  weekly/monthly/quarterly cadence is one author's habit. Nothing enforces it and nothing
  breaks if you ignore it or invert it. Delete the file, or replace the cadence table with
  your own, without touching anything else.
- **These docs were written by the same author whose claims they describe.** `EVIDENCE.md`
  says so itself. Treat the reproduction commands, not the prose, as the check.
