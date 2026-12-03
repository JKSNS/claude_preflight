# ARCHITECTURE - claude_preflight

The maintained system-design spine. **Single source of truth for how this bundle fits together and why.** Reloaded when reasoning about structure; reconciled when a feature lands (the coherence layer).

Granularity is deliberately **subsystem-level, not per-file** - a row per script is ceremony that drifts. Per-file existence is covered by the declared→disk drift check in `governance-check.sh`. This doc answers "what are the parts, what do they own, and what must stay true."

_v1 authored 2026-05-25; reconciled 2026-05-27 to Cedar-only (Rego/OPA purged - ADR 0006); 2026-05-29 lifecycle + visual pass (doctor/upgrade/rollback/adopt, ship-surface drift gate, mechanized net-benefit replay). Inventory: ~50 scripts · 11 hooks · Cedar policy bundle (`governance/policy/cedar/`) · 21 self-test suites. Deepen rows as subsystems change; do not let this go stale (regenerate intent, not history)._

## Mission

A drop-in bundle that makes an agent **governed** (it cannot take destructive or
doctrine-violating actions) and **coherent** (it does not lose the architecture,
rules, and decisions across compaction). Thesis: **scaffold > model** - the durable
value is the scaffold around any model, not the model. Success is not a perf metric:
it is "drops into any project and keeps the agent coherent and governed."

## System at a glance

How the subsystems connect - the **governed** half (left) gates every action, the
**coherent** half (centre) re-injects the design each session, and the **executable
assurance** layer (bottom) guarantees neither can silently rot.

```mermaid
flowchart TB
    AGENT(["Agent · any model"])

    subgraph GOV["Governed - enforcement"]
        HOOKS["Hooks<br/>PreToolUse · Stop · PreCompact"]
        GATE["Policy gate<br/>cedar-eval → agent-gate → Cedar policies"]
        RATIFY["Ratify queue<br/>human-approved doctrine writes"]
    end

    subgraph COH["Coherent - anti-forgetting"]
        SPINE["Design spine<br/>docs/ARCHITECTURE.md + ADRs"]
        BUNDLE["Session bundle<br/>compile-session-start.sh ≤15K"]
        MEM["Memory → doctrine<br/>inbox → PROMOTION_QUEUE"]
    end

    subgraph ASSURE["Executable assurance"]
        SELFTEST["self-test · 21 suites"]
        DRIFT["ship_surface_drift"]
        REPLAY["ab-replay · net-benefit"]
    end

    AGENT -->|every tool call| HOOKS --> GATE
    GATE -->|allow / approval / deny| AGENT
    RATIFY -->|gates doctrine writes| GATE
    BUNDLE -->|re-injects each session| AGENT
    SPINE --> BUNDLE
    MEM --> SPINE
    SELFTEST --> DRIFT & REPLAY
    DRIFT -. guards .-> GATE
    DRIFT -. guards .-> SPINE
    REPLAY -. proves value of .-> GATE
```

### Gate request flow

Every tool call is authorized **before it runs**. Cedar present → full evaluation;
cedar absent → degraded-but-bootstrappable (blocks danger, never bricks the session).

```mermaid
flowchart TD
    T["Agent tool call<br/>Bash · Edit · Write · …"] --> H{cedar binary present?}
    H -->|yes| TOK["cedar-eval.sh<br/>tokenize → context flags"]
    H -->|no| DEG["DEGRADED<br/>tokenizer-only verdict"]
    TOK --> CED{cedar authorize}
    CED -->|permit, no doctrine write| ALLOW["[OK] allow"]
    CED -->|permit, shell write to doctrine| APPR["⏸ require approval"]
    CED -->|forbid · dangerous / secret| DENY[" deny - hard"]
    CED -->|forbid · gateable| APPR
    DEG -->|dangerous / doctrine / secret| DENY
    DEG -->|reads · benign · cedar-install| ALLOW
    APPR -->|human marker or /preflight --ratify| ALLOW
```

### Anti-forgetting loop

The failure this fights: an agent builds features well but loses the bigger picture
across compaction. Every session and every compaction re-confronts it with the spine.

```mermaid
flowchart LR
    S["SessionStart"] --> I["inject spine + doctrine + memory<br/>≤15K tokens"]
    I --> W["Agent works - coherent on the design"]
    W --> C{context full?}
    C -->|no| W
    C -->|yes| SY["PreCompact synthesize"] --> S
    W -->|durable rule learned| P["inbox → PROMOTION_QUEUE → doctrine"] --> I
```

### Ratify lifecycle (human stays in control of doctrine)

The agent never self-applies strict/mutation doctrine; it stages and the human applies.
A **strict-class** change to the gate engine itself escalates further: it is validated
on a *copy* (self-test + golden-regression), then cross-vendor reviewed and councilled
**before** it is even staged for the human - so a flawed gate change is caught before it
can reach `main` (e.g. 2026-06-03: the `/bin/rm` fix passed this and was ratified; a
broader regex-normalizer was **HELD** by the council for introducing a false-positive).

```mermaid
flowchart TD
    CH["Agent proposes change"] --> K{class?}
    K -->|additive new file<br/>scaffolding path| SELF["self-approve<br/>after showing content"]
    K -->|mutation<br/>existing doctrine| ST["ratify-queue.sh stage"]
    K -->|strict-class<br/>gate engine · constitution| SV["validate on a COPY<br/>self-test + golden regressions"]
    SV --> XV["cross-vendor review<br/>/codex:rescue"]
    XV --> CO{"council · multi-lens<br/>security · doctrine · strategy"}
    CO -->|consensus RATIFY| ST
    CO -->|HOLD| RE
    ST --> HU{"human · /preflight --ratify<br/>review full diff"}
    HU -->|approve| AP["write verbatim · log · clear · re-run self-test"]
    HU -->|reject| RE["re-stage / drop · record the negative result"]
```

## Subsystems

| Subsystem | Purpose | Lives in | Depends on | Consumed by | Invariants |
|---|---|---|---|---|---|
| **Policy engine** | Authorize/deny every agent tool-call | `governance/policy/cedar/*`, `scripts/gate/cedar-eval.sh`, `scripts/gate/agent-gate.sh` | Cedar (sole engine - ADR 0006) | PreToolUse hook | Enforcement lives in `cedar-eval.sh` tokenizers; strict-class gated on BOTH the Write and shell paths (`writes_doctrine`); golden suites are the regression guard; fail-**closed** on strict-class; degraded if the cedar toolchain is absent (blocks dangerous shell, secret reads and doctrine writes, allows the rest) |
| **Hooks** | Intercept lifecycle events | `hooks/*.sh` (11) | scripts, policy engine | Claude Code harness (global + project `settings.json`) | Fail-open (`trap 'exit 0' ERR`); `stop_hook_active` loop-guard; env disable per hook |
| **Portability adapters** | Expose the gate / bundle / contract to non-Claude runtimes (opencode, Hermes, Codex) | `scripts/adapters/{gate,session,contract}-shim.sh`, `scripts/adapters/README.md`, `docs/PORTABILITY.md` | policy engine, `compile-session-start.sh`, Stop-hook detectors | a runtime's pre-tool / session / end-of-turn hook | Pure delegation (cannot drift from what they wrap); gate-shim **fails closed** + sanitizes the payload (no caller-forged approval/identity/environment); `portability_check.sh` pins shim==Stop-hook and the fail-closed/forgery paths |
| **Memory lifecycle** | Turn instructions into enforced doctrine | `memory/inbox.md`, `PROMOTION_QUEUE.md`, `scripts/governance/memory-promote.sh`, `session-synthesize.sh`, `cross-project-ingest.sh` | auto-memory, PreCompact hook | doctrine docs, policy-map | A rule asked twice is a promotion failure; promote, don't repeat |
| **Drift audit** | Detect divergence between doctrine and reality | `scripts/governance/governance-check.sh`, `self-test.sh` (23 suites), `staleness-scan.sh`, `tests/golden_{shell,filesystem}.py`, `tests/cedar_live.py`, `tests/ship_surface_drift.py`, `tests/acceptance_matrix.sh`, `scripts/measure/ab-replay.sh`, the enforcement-proof trio (`policy_mutation_check` · `gate_causation_check` · `gate_adversarial_check`), `tests/portability_check.sh` | policy, docs, graph, installed surface | weekly `preflight.sh --refresh`, self-test loop, `preflight-doctor.sh` | Executable checks beat prose; goldens pin gate verdicts; `cedar_live` fails if the gate is inert; `ship_surface_drift` fails if any legacy-engine ref enters the drop-in payload (drift is a test, not a manual grep); the trio proves the gate is *load-bearing* (mutation flips a verdict, causation pins the policy, adversarial holds under obfuscation + discloses open bypasses); `ab_replay` fails if the bundle stops no more harm than vanilla |
| **Coherence layer** | Anti-forgetting for **design**: reinject the spine + gate cohesion at feature-land | this doc, `methodology/decisions/`, coherence checks in `governance-check.sh`, spine reinjection in `compile-session-start.sh` | drift audit, ADRs | `coherence` feature (per-project marker) | Spine reinjected every session/compaction; the reinjected spine BODY is regression-pinned (`amnesia_regression` source-fidelity check - the bundle's Section 1b must match the spine's actual first 60 lines, 2026-06-08); architectural-class change (incl. a populated spine in ANY domain) requires an ADR; graph-independent |
| **Decision support** | Multi-lens review before high-stakes outputs | `scripts/governance/council.sh`, `adversarial-audit.sh`, `dual-vendor-check.sh`, `codex-pair.sh`, `confidence-gate.sh` | Codex (optional), subagents, Ollama (optional) | agent on demand / pre-presentation | Reviewer ≠ author; council reserved for genuine multi-option decisions (overuse warned) |
| **Knowledge graph** | Structural view of the codebase | `scripts/graphify-*.sh`, `graphify-out/` | `graphifyy` (pip), Ollama (optional, semantic) | architecture questions, staleness scan | AST-only by default (no API cost); never auto-delete on orphan signal |
| **Session bundle / continuity** | Keep the agent sharp across compaction | `scripts/session/compile-session-start.sh`, `prime-session.sh`, `context-pack.sh`, `project-ingest.sh`, `continuum.sh` | docs, memory, COMPLETED.md | SessionStart + PreCompact hooks | Bundle ≤15K tokens; every compaction yields a *sharper* post-compact agent |
| **Goal / execution** | Track milestones and structured work arcs | `scripts/extras/milestone.sh`, `wave.sh`, `experiment.sh`, `outcome-ledger.sh`, `capability-radar.sh` | memory, receipts | `/goal`, `/loop` | One canonical runner (`wave.sh`); no per-wave `/tmp` orchestrators |
| **Claim measurement** _(2026-07-30)_ | Attach NUMBERS to the claims that were previously asserted: anti-forgetting, drop-in portability, and the thesis itself. Results - including the two that came back NEGATIVE - are consolidated in `docs/EVIDENCE.md`, which is the single place a reader checks a claim against the command that produces it | `tests/coherence_benchmark.py`, `tests/dropin_gauntlet.sh`, `tests/injection_ab.py`, `docs/EVIDENCE.md` | session bundle, `preflight-adopt.sh`, the real PreToolUse hook, headless `claude -p` | on demand (NOT self-test: the benchmark spends tokens on nested sessions; the gauntlet needs foreign repos on disk) | Coherence is measured against **rediscovery**, never against a blank agent - comparing an injected agent to an uninformed one is a strawman; the gauntlet asserts governance through the **real hook** with the adopted project as cwd, never by calling `agent-gate.sh` directly (that proves the engine, not the enforcement path); the gauntlet copies every target and never writes to a source project |
| **Privilege separation** _(ADR 0010, design only)_ | Make gate integrity enforced by the OS rather than by agent good behavior | `docs/PRIVILEGE_SEPARATION.md`, `methodology/decisions/0010-*.md` | OS uids, root at install time | `preflight harden --privilege-separation` (not yet implemented) | Enforcement machinery owned by a service account, agent gets r-x and never w; approval channel outside the agent's writable tree; the disable switch leaves the environment; until the six adversarial tests pass **as the agent uid**, the README must say gate integrity is behavioral, not enforced |
| **Install / lifecycle** | Install (new project + existing project), health, upgrade, rollback, feature-toggle, snapshot, teardown | `scripts/governance/governance-init.sh`, `install.sh`, `preflight-adopt.sh` (existing project), `preflight-doctor.sh`, `preflight-upgrade.sh`, `preflight-rollback.sh`, `preflight-migrate-cedar.sh`, `preflight-feature.sh`, `snapshot.sh`, `self-update.sh`, `fresh.sh`, `repair-hooks.sh`, `uninstall.sh` | git, filesystem | operator, `/preflight` skill | New project (`install.sh`) and existing project (`preflight-adopt.sh`) are **separate paths**; adopt preserves existing doctrine + never auto-wires the gate; destructive ops snapshot first; upgrade backs up before re-syncing; rollback never deletes project doctrine |

## Cross-subsystem invariants

- **Authority order:** defined in `governance/templates/CONSTITUTION.md` (rule-of-law). In this repo: CONSTITUTION → `AGENTS.md` (operational rules-of-engagement) → ADRs (`methodology/decisions/`) → templates → memory. Executable gates beat agent judgment beat prose. (The methodology-tree CONSTITUTION/PRINCIPLES/PROTOCOLS are *templates* under `governance/templates/methodology-tree/`, not live files at `methodology/`.)
- **The bundle dogfoods its own discipline.** `governance-check.sh` historically self-skipped on this tree (`:72-76`); a separate coherence path now runs here. If this repo can't pass a check it ships, the check is wrong or the repo is incoherent - either way, fix it.
- **No CI as a coherence mechanism.** Enforcement is hooks + tests + self-test, not GitHub Actions.

## Decisions

Architectural decisions and their rationale live in `methodology/decisions/` (ADRs). Treat that folder as a reference set and starting point: a new hook, policy module, or dispatcher script without *some* ADR is a coherence finding.
