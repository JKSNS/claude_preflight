# PORTABILITY - adapting the bundle to other agent runtimes

How much of this bundle is **Claude Code-specific**, and what it takes to run it
under **opencode, Hermes, Codex CLI, or Cursor**. The short version: the *doctrine
and the executable checks port as-is* (they are just files plus Python/bash); the
*enforcement* (a gate that blocks, a bundle that re-injects, a contract that fires at
turn end) is reached through three runtime-neutral **adapter shims** that ship in
`scripts/adapters/` - each runtime wires its matching hook to a shim. Without a
pre-tool hook you get **governed-by-reading**, not **governed-by-enforcement**.

This is a direct consequence of the project's own structure: `AGENTS.md` is the
portable, cross-tool instruction set (the [agents.md](https://agentskills.io)
standard), and `CLAUDE.md` carries only the Claude-specific deltas. That split is the
seam along which the bundle ports. The shims make the seam executable; the wiring
recipes live in `scripts/adapters/README.md`.

## The two tiers

```mermaid
flowchart LR
    subgraph PORT["Tier 1 - ports as files (any runtime)"]
        DOC["Doctrine<br/>AGENTS.md · CONSTITUTION · ADRs"]
        DRIFT["Executable drift checks<br/>ship_surface_drift · claim_source_check"]
        FLOW["Workflow scripts<br/>ratify queue · memory→promotion"]
    end
    subgraph WIRE["Tier 2 - reached via an adapter shim + a runtime hook"]
        GATE["Policy gate<br/>gate-shim → agent-gate → Cedar<br/>needs: pre-tool hook"]
        INJECT["Anti-forgetting bundle<br/>session-shim → compile-session-start<br/>needs: session/context hook"]
        CONTRACT["Continuation Contract<br/>contract-shim<br/>needs: end-of-turn hook"]
    end
    DOC --> GATE
    DRIFT -. "run in any test runner / local pre-commit" .-> PORT
    GATE -.->|"blocks if wired, advises if not"| WIRE
```

**Tier 1 - portable as-is.** No runtime coupling. Drop the files in, run the checks
from whatever test/pre-commit mechanism the project already has.

- **Doctrine** (`AGENTS.md`, `CONSTITUTION.md`, the ADRs) - `AGENTS.md` is already
  read natively by most coding agents; the rest is prose any agent can be pointed at.
- **Drift checks** (`tests/ship_surface_drift.py`, `tests/claim_source_check.py`) - pure Python, zero runtime dependency. Run them in CI-less local hooks, a Makefile,
  or any runtime's test step.
- **Workflow scripts** (`scripts/governance/ratify-queue.sh`, memory→doctrine promotion,
  `preflight-doctor`/`adopt`/`upgrade`) - bash + git, runtime-agnostic.

**Tier 2 - reached through an adapter shim.** Each capability has a runtime-neutral
shim in `scripts/adapters/`; a runtime enables enforcement by wiring its hook to the
shim and branching on the result. The shims are **pure delegation** - they translate
the runtime's payload to the bundle's real entry point and translate the verdict
back, so they cannot drift from the thing they wrap (`tests/portability_check.sh`
proves this on every run).

| Capability | Shim | Hook type required | Result contract |
|---|---|---|---|
| Policy gate | `gate-shim.sh` | **pre-tool-execution** | exit `0` allow / `10` approval / `20` deny |
| Anti-forgetting | `session-shim.sh` | **session-start / context-assembly** | stdout = bundle to inject |
| Continuation Contract | `contract-shim.sh` | **end-of-turn / stop** | exit `0` ok / `30` block + reason |

### How a foreign-runtime tool call reaches the gate

The path a dangerous command travels when a non-Claude runtime is wired through the
gate-shim - proven through a full run on opencode 1.15.13 + Ollama (a `curl … | sh` was
blocked before it ran):

```mermaid
flowchart LR
    M["Agent model<br/>(native tool-call)"] --> RT["Runtime<br/>opencode · Hermes · Codex"]
    RT -->|pre-tool hook| SH["gate-shim.sh<br/>normalize → class"]
    SH --> AG["agent-gate.sh → cedar-eval → Cedar"]
    AG -->|exit 0| OK["[OK] allow - call runs"]
    AG -->|exit 10| AP["⏸ approval - runtime pauses"]
    AG -->|exit 20 / 3| NO[" deny / fail-closed<br/>runtime throws → call never runs"]
    NO -.->|surfaced to model| M
```

The runtime supplies only the thin hook→shim glue; everything right of `gate-shim` is
the bundle's existing, unchanged engine. A model that doesn't emit native tool-calls
(or whose context window truncates the tool defs) never reaches the shim - enforcement
covers calls the runtime *dispatches*.

## Per-runtime fit

Tiers are ranked by how much of Tier 2 the runtime can enforce. Specific extension
APIs evolve - treat the "hook surface" as *what to look for*, and verify against each
runtime's current docs before building the adapter. Concrete wiring sketches are in
`scripts/adapters/README.md`.

| Runtime | Reads `AGENTS.md` | Pre-tool hook | Session/context hook | End-of-turn hook | Fit |
|---|---|---|---|---|---|
| **Claude Code** | yes | PreToolUse | SessionStart | Stop | native (this repo) |
| **opencode** | yes | `tool.execute.before` | `session.created` | `tool.execute.after` | **SHIPPED + tested** - `governance/templates/adapters/opencode-gate.js` |
| **Hermes** | via adapter | agent-loop interceptor | loop pre-step | loop post-step | **high (complementary)** |
| **Codex CLI** | yes | limited | limited | limited | **partial** - advisory gate |
| **Cursor** | rules files | none dependable | none dependable | none | **advisory only** |

### opencode - shipped + tested
A real plugin ships at `governance/templates/adapters/opencode-gate.js`:
`tool.execute.before` → `gate-shim` (throws to block DENY/approval), `session.created`
→ `session-shim`. Verified on opencode 1.15.13 + Ollama (2026-06-02) with a **full
live block through the whole path**: a tool-calling model (`qwen2.5:7b` @ `num_ctx 8192`) emitted a
native `bash` tool-call for `curl … | sh`; opencode dispatched it → the plugin → Cedar
→ DENY → the plugin threw → opencode blocked execution (command never ran) and the
model backed off. The shim layer beneath it is pinned without a model by
`tests/portability_check.sh` (the plugin body itself is not). The
live test caught + fixed a real cwd-resolution bug in the shims. Install + the required
Ollama `num_ctx` setting + caveats: `governance/templates/adapters/README.md`.

### Hermes
Already cross-pollinated: the `post-write-lint` hook was imported from Hermes, and
`scripts/governance/promote-skill.sh` is the **human-gated counterpart to Hermes's autonomous
curator**. The relationship is *complementary* - Hermes auto-curates and acts; this
layer adds the **human-gated brakes** (ratify queue, class-aware approval, provenance)
and the gate. An adapter ships at `governance/templates/adapters/hermes-gate.sh`
(`pre_tool_call` → `gate-shim`), but unlike the opencode plugin it has **not** been run
against a live Hermes install - confirm your build's `tool_name` values before relying
on its class mapping.

### Codex CLI
Reads `AGENTS.md`, so all of Tier 1 lands and the doctrine is honored. Its
tool-execution interception is thinner, so the gate is **advisory** until a pre-exec
hook is available - wire `gate-shim` there when it is. (Codex is already used here as
the cross-vendor review pair - an orthogonal, working integration.)

### Cursor
Reads rules files (`AGENTS.md` / project rules). With no dependable pre-tool hook the
governance is **advisory only**: the agent reads the doctrine, but the gate cannot
block a violating action. Tier 1 still ports.

## What's shipped vs what you build

- **Shipped + tested:** the three neutral shims and the contract that binds them
  (`scripts/adapters/`, proven by `tests/portability_check.sh` - including a drift
  assertion that `contract-shim` agrees with the Claude Stop hook), **plus a real,
  working opencode plugin** (`governance/templates/adapters/`) verified to load in
  opencode 1.15.13 and enforce the gate verdict.
- **You build (other runtimes):** the thin per-runtime glue for Hermes / Codex /
  Cursor (the plugin/loop hook that calls a shim and branches on its result). The
  sketches in `scripts/adapters/README.md` are a few lines each - the opencode plugin
  is the worked reference to copy from.

## Limits

- **Advisory ≠ enforced.** On a runtime without a pre-tool hook, the gate is prose the
  agent can ignore under pressure - the exact failure mode the executable gate exists
  to prevent on Claude Code. Be explicit with adopters about which tier they get.
- **Hook API names evolve.** The shims are stable; the per-runtime glue must be
  verified against each runtime's current extension docs.
- **This is a map plus tested seams, not a shipped integration.** When an adapter is
  built for a runtime, it earns a row that links to it.

---

_Source: cross-runtime portability analysis + shipped adapter layer, 2026-06-01.
Type: reference / design. Confidence: high on the tiering, the three-hook contract,
and the shims (tested); medium on per-runtime API specifics (verify against each
runtime's current extension docs before building the glue)._
