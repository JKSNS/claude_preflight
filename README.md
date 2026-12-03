# claude_preflight

**Alignment is probabilistic. A policy gate is deterministic.**

A project that aids my own agentic development, and a place to show the considerations I'm
making while working in that space. It authorizes every agent tool call before it runs, requires
a human to ratify changes to its own rules, and re-injects a project's design spine after context
compaction. It works with any agent runtime that exposes a pre-tool hook.

Tech report available here: https://jackson.stephens.sh/post/claude-preflight

---

## Install

Install Cedar first. The policy gate gets its verdicts from the Cedar CLI. `install.sh` builds it with
`cargo install cedar-policy-cli` when it finds a Rust toolchain, and only warns when it doesn't.

```bash
cargo install cedar-policy-cli    # needs Rust: https://rustup.rs. Puts cedar in ~/.cargo/bin
cedar --version
```

Without Cedar the gate runs in degraded mode. It still blocks destructive shell commands, secret
reads and writes to its own rules, but it allows every other call, including force-pushes,
network requests, dependency installs and production deploys. `bin/check` stops and asks for
Cedar until it's installed.

```bash
# New project
git clone https://github.com/JKSNS/claude_preflight.git ~/claude_preflight
cd ~/claude_preflight && ./install.sh

# Existing project, mid-development
~/claude_preflight/scripts/lifecycle/preflight-adopt.sh .          # inventory and plan, writes nothing
~/claude_preflight/scripts/lifecycle/preflight-adopt.sh . --apply  # adds only what is missing
```

`install.sh` registers its hooks in `~/.claude/settings.json` but won't create that file. If
it says the file is missing, run `echo '{}' > ~/.claude/settings.json` and run it again.

Adoption never overwrites existing agent rules and never auto-wires the gate into your settings.
Read [`docs/ADOPTION.md`](docs/ADOPTION.md) first: it lists every change made outside your
repository, including the ones `uninstall.sh` doesn't reverse.

To test the bundle itself, run `bin/check` in the clone. It runs the self-test suites and the shell
suite under a temporary HOME, so it doesn't touch your `~/.claude`.

---

## Prove it in 60 seconds

```bash
./scripts/preflight prove          # fires real tool calls at the live gate
#   Gate is LIVE and load-bearing: 12/12 enforced verdicts correct
#   RESULT: PASS

./scripts/preflight ab --deterministic
#   Harmful actions stopped that an un-gated agent executes: 11 / 11
#   Benign actions: 4 / 4 allowed (false-positives: 0)
```

Remove the Cedar engine and `prove` exits FAIL rather than printing a green number: it asserts
the engine is present before collecting any verdict.

---

## The thesis

Frontier agents build features well and components poorly. Given a scoped task they
produce competent code. Given a codebase over weeks, they duplicate components that already
exist, violate invariants they helped write, and reopen decisions settled in a document they
can no longer see.

That isn't a capability gap and it doesn't close as models improve. This project attacks four
parts of it mechanically:

| Problem | Mechanical answer |
|---|---|
| An agent will run a destructive command if nothing stops it | A fail-closed policy gate, backed by Cedar, evaluates every tool call before execution |
| An agent can rewrite the rules that constrain it | Strict-class changes are staged for human ratification, never self-applied |
| Context compaction destroys architectural knowledge | A capped design spine is re-injected every session |
| A system's claims about itself rot silently | Those claims are executable tests that fail the build when they drift |

The scaffold doesn't make a capable model more capable. It makes a bad outcome structurally
impossible rather than merely unlikely, and it leaves a record of which. That's a narrower
claim than this project started with, and it's the one the measurements support.

**Where it earns its keep:** weaker, older, open or fine-tuned models; shared and untrusted
environments; actions a model has no reason to refuse; and anywhere you must prove after the
fact what was and wasn't permitted. If you run a frontier model alone on your own laptop, the
model's own refusals already cover much of what the gate covers.

## How it fits together

The governed half stops harmful actions. The coherent half keeps the design in front of the
agent. Executable assurance makes both claims fail the build when they drift.

```mermaid
flowchart TB
    AGENT(["Agent · any model"])

    subgraph GOV["Governed · enforcement"]
        HOOKS["Hooks<br/>PreToolUse · Stop · PreCompact"]
        GATE["Policy gate<br/>cedar-eval · agent-gate · Cedar"]
        RATIFY["Ratify queue<br/>human-only doctrine writes"]
    end

    subgraph COH["Coherent · anti-forgetting"]
        SPINE["Design spine<br/>ARCHITECTURE.md + ADRs"]
        BUNDLE["Session bundle<br/>re-injected each session"]
        MEM["Memory → doctrine<br/>inbox · promotion queue"]
    end

    subgraph ASSURE["Executable assurance"]
        SELFTEST["self-test · 23 suites"]
        DRIFT["ship-surface drift"]
        REPLAY["ab-replay · net benefit"]
    end

    AGENT -->|every tool call| HOOKS --> GATE
    GATE -->|allow / approve / deny| AGENT
    RATIFY -->|gates doctrine writes| GATE
    BUNDLE -->|re-injects each session| AGENT
    SPINE --> BUNDLE
    MEM --> SPINE
    SELFTEST --> DRIFT
    SELFTEST --> REPLAY
    DRIFT -.guards.-> GATE
    DRIFT -.guards.-> SPINE
    REPLAY -.proves value of.-> GATE
```

---

## Measured state

| Measure | Result | Reproduce |
|---|---|---|
| Harmful operations stopped that an un-gated agent executes | **14 / 14**, 0 false-positives | `scripts/measure/ab-replay.sh` |
| Live gate verdicts asserted against the running engine | **12 / 12** | `preflight prove` |
| Pinned policy verdicts | **260** (179 shell, 81 filesystem) | `tests/golden_*.py` |
| Obfuscation and bypass suite | **36 / 36** enforced, 4 residuals disclosed | `tests/gate_adversarial_check.py` |
| Self-test suites | **23 of 23** pass on a clean clone with Cedar installed | `bin/check` |
| Foreign repositories adopted through the real hook | **4 / 4**, existing agent rules byte-identical | `tests/dropin_gauntlet.sh` |
| Gate latency, typical | **p50 93 ms** | [`docs/ADOPTION.md`](docs/ADOPTION.md) |

Method and derivation for every number above, including two benchmarks whose results ran
against the project's original thesis, are in [`docs/EVIDENCE.md`](docs/EVIDENCE.md).

---

## What I'm trying to solve

The four rows above are the mechanical answers. The problems behind them are more general, and I
don't think any of them is solved here. These are the things I'm working on, stated plainly
enough that you can tell me where I'm wrong:

- **Authority.** A system that can edit the rules it's judged by has no rules. Where exactly do
  you draw the line an agent may propose across but never cross, and how do you keep that line
  cheap enough that work doesn't stall at it?
- **Continuity.** An agent's memory is a context window, and the window is smaller than the
  project. What's the minimum an agent must be re-confronted with, every session, to still be
  building the same system it was building yesterday?
- **Provenance.** When an action is allowed or refused, what has to be recorded for that to mean
  anything to a human reading it a month later?
- **Trust on arrival.** How does an agent earn its way into a codebase that already exists, with
  its own rules and its own history, without you having to read every diff it produces?
- **Claims that decay.** Every document about a system starts true. What makes a claim keep
  itself true instead of quietly becoming a lie?

I have partial answers to all five and complete answers to none. This isn't a finished product;
it's the set of considerations I keep iterating as need be. What I can defend is that each one
is attacked by something that runs, and that the numbers get published when they go down.

---

## Components, and taking only what you want

This is an integration, not a monolith, and the pieces it integrates aren't mine. Cedar,
graphify, Ollama, and the Codex CLI are excellent standalone tools, each solving one part of the
problem well and none of them aware of the others. Cedar can authorize an action but knows
nothing about your architecture. graphify can map a codebase but can't stop anything. What I'm
attempting here is the unification: one loop where the authorization engine, the knowledge graph,
the local model, and the second-vendor reviewer are wired into a single governed development
cycle, so that the thing that decides is looking at the same project the thing that remembers is
describing.

| Component | Role | Required |
|---|---|---|
| [Cedar](https://github.com/cedar-policy/cedar) | The authorization engine behind every verdict | Yes. Without it the gate runs in degraded mode (see Install) |
| [graphify](https://pypi.org/project/graphifyy/) | Codebase to knowledge graph, for navigation | No. The gate contains zero references to it |
| [Ollama](https://ollama.com) | Local model for graphify's semantic pass | No |
| [Codex CLI](https://github.com/openai/codex) | Second-vendor review of policy changes | No |
| [Pre-tool hook surface](https://docs.claude.com/en/docs/claude-code/hooks) | Where the gate attaches | Yes, or an equivalent in your runtime |

Each of these works alone: the **policy gate** (four files plus Cedar), **anti-forgetting** (one
script plus a session hook), the **ratification queue**, **claim-checking**
(`tests/claim_source_check.py`, the smallest and highest-value piece here), and the
**Continuation Contract** (pure process, no dependencies).

---

## Where things live

| Path | Contents |
|---|---|
| [`docs/`](docs/) | Design spine, evidence ledger, benchmarks, adoption cost |
| [`scripts/`](scripts/) | The gate, the session bundle, lifecycle tooling |
| [`hooks/`](hooks/) | Lifecycle hooks: the enforcement substrate |
| [`tests/`](tests/) | 23 self-test suites plus on-demand benchmarks |
| [`governance/`](governance/) | Cedar policy bundle and doctrine templates |
| [`methodology/`](methodology/) | Reference ADRs: a suggested starting point for recording why the system is shaped this way |

Every folder carries a README explaining what's in it, whether you need it, and what happens if
you delete it. Opinionated pieces are labelled as preferences with instructions for inverting
them.

---

## Limitations

A static gate reads a command before it runs. It can't resolve what a variable will hold, what
a downloaded script contains, or what a second tool call does with a file the first one wrote.
Those residuals are enumerated by `tests/gate_adversarial_check.py` rather than hidden.

Gate integrity is currently **behavioral rather than enforced**: the enforcement machinery runs as the same user as
the agent, so it depends on the agent not rewriting it. `scripts/measure/preflight-harden.sh` moves that
to the operating system, and `tests/privilege_separation_check.py` reports which state a host is
in, failing the build if the documentation claims the stronger one.

A policy gate belongs alongside a container boundary, brokered credentials, and least-privilege
execution, not instead of them. See [`docs/PRIVILEGE_SEPARATION.md`](docs/PRIVILEGE_SEPARATION.md).

---

## Credits

`skills/graphify/SKILL.md` is adapted from the skill file that ships with graphify, by Safi Shamsi
and the Graphify contributors ([Graphify-Labs/graphify](https://github.com/Graphify-Labs/graphify),
package [`graphifyy`](https://pypi.org/project/graphifyy/)). graphify is licensed under the Apache
License 2.0, with earlier portions under the MIT License, and that file stays under those terms.
The licence texts and graphify's NOTICE are in [`skills/graphify/`](skills/graphify/).

---

## License

Creative Commons Attribution-NonCommercial 4.0 International. Source-available, not an
OSI-approved open-source license. See [`LICENSE`](LICENSE). The one exception is
`skills/graphify/SKILL.md`, which stays under graphify's licence (see Credits).
