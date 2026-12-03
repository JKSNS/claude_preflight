# Value-add map

> **Validation status.** ONE primitive is now measured net-positive: the
> **policy gate is `replay-positive`** - `scripts/measure/ab-replay.sh` measures it stopping 13/14
> dangerous operations vanilla Claude Code would execute (0 benign false-positives), and
> `preflight-adopt` preserving project doctrine a naive install destroys. That is mechanized
> net-benefit on the DETERMINISTIC primitives (no agent sessions). **Everything else remains
> `smoke-tested` or `unvalidated`** - the COMPOUNDING / agent-task value (compaction recovery,
> decision quality, feature-delivery overhead) is still UNMEASURED and needs live A/B
> (`scripts/extras/ab-validate.sh`), not yet run.
> So: read "value-add" as **"gate measured-positive; the rest designed, not yet measured."**
> The costs (session-bundle tokens, gate latency, capture/council overhead) are real and present.


Per-primitive analysis of the claude_preflight bundle. For each primitive: when it adds value, when it adds friction with no value, when it actively hurts, how to disable it, and current validation status.

This document exists to answer: **is the bundle a net value-add for my project, and if some part of it isn't, how do I turn it off?**

## Validation status labels

- `unvalidated` - exists, no formal evidence of value
- `smoke-tested` - proven to function correctly via `install_smoke` / `self-test`
- `A/B-positive` - measured to add value vs vanilla Claude Code in `scripts/extras/ab-validate.sh`
- `A/B-negative` - measured to HURT vs vanilla; re-evaluate before keeping

As of 2026-05-29, NO primitive has `A/B-positive` status - the A/B runner hasn't been run (see the validation-status note at the top). All are `smoke-tested` or `unvalidated`.

## How to read this doc

If you are a user deciding what to enable: start with the **default-on** primitives, then enable opt-ins by need.

If you are evaluating whether to deploy claude_preflight to your project: read the **harm cases** carefully. A primitive that fits 90% of projects can be wrong for yours.

If a primitive's harm case applies: use its **disable path** before assuming the bundle "doesn't fit." Most primitives are independently switchable.

---

## Doctrine + governance

### Cedar policy gate

**Default**: on (after `./install.sh`)
**Value case**: catches destructive commands (`rm -rf /`, force-push to main, secret-file reads) before they execute; surfaces the policy reasoning in plain text; the dispatcher routes all gateable classes through Cedar (sole engine - ADR 0006).
**Harm case**: fires false positives on legitimate ops (e.g., a planned `git push --force` on a feature branch); the approval marker (`touch .agent/.gate-approve`) breaks the inner loop for batch destructive ops. On fast-moving solo projects with no security boundary, the gate adds latency for no risk reduction.
**Disable path**: remove the `PreToolUse` hook from `~/.claude/settings.json`; or set `PREFLIGHT_POLICY_ENGINE=permit-all` (env var, not committed).
**Validation status**: `replay-positive` - `scripts/measure/ab-replay.sh` measures the gate stopping 13/14 dangerous operations vanilla CC executes (0 benign false-positives); regression-pinned by golden_shell + golden_filesystem + cedar_live + ship_surface_drift in self-test. (Compounding/agent-task value still needs live A/B.)

### Constitution / AGENTS.md doctrine layer

**Default**: on after `governance-init`; off otherwise
**Value case**: makes invariants explicit so the agent has a citable rule to refuse against (rather than rationalizing per-turn); cross-session consistency.
**Harm case**: prose-only doctrine that the agent under pressure interprets flexibly (this IS an explicit anti-pattern - see `ANTI_PATTERNS.md`); doctrine drift from the actual codebase (stale architecture belief).
**Disable path**: don't run `governance-init`; or delete `governance/CONSTITUTION.md` and `governance/AGENTS.md`.
**Validation status**: `unvalidated` for outcome impact; `smoke-tested` for presence (the ingest script reads them, agent loads them at session start).

---

## Memory + capture

### Memory inbox + promotion queue

**Default**: on
**Value case**: durable user instructions don't get forgotten; promotion to canonical doctrine is auditable; user doesn't repeat themselves.
**Harm case**: capture overhead - every user instruction triggers a write. For one-off instructions that never need to be remembered, this is noise.
**Disable path**: remove the `UserPromptSubmit` hook that auto-captures; agent can still manually call `scripts/extras/idea-log.sh capture` when warranted.
**Validation status**: `smoke-tested` (capture mechanism works; promotion lifecycle has been exercised).

### Idea log

**Default**: on
**Value case**: captures verbatim user thoughts at the moment they're said, profanity-stripped; gives a trail of how the project's direction emerged; supports the "I had an idea, where did I put it" recovery case.
**Harm case**: chatty users generate a long log that nobody re-reads; capture interrupts flow when triggered overly broadly.
**Disable path**: stop calling `scripts/extras/idea-log.sh capture` from prompt-handling logic.
**Validation status**: `smoke-tested`.

### Auto-memory layer (`~/.claude/projects/<slug>/memory/`)

**Default**: on (this is a Claude Code native feature the bundle relies on; not bundle-specific)
**Value case**: agent learns user preferences across sessions without the user re-stating them.
**Harm case**: a memory captured wrong becomes a load-bearing wrong belief; memories conflict with current code state (the bundle already encodes "verify before recommending from memory" in its session-start prompt).
**Disable path**: this is upstream Claude Code; manage at the `~/.claude/` level, not in the bundle.
**Validation status**: `smoke-tested` (the bundle reads/writes correctly; doesn't validate that the memories are *correct*).

---

## Decision support

### Council (`scripts/governance/council.sh`)

**Default**: opt-in (invoked explicitly by trigger phrases like "council this," "war room," "pressure-test")
**Value case**: surfaces blind spots before high-stakes decisions; the 5-lens / 5-reviewer / chairman structure forces multi-angle scrutiny; converts gut decisions into auditable artifacts.
**Harm case**: token-heavy (11 model calls per question); becomes procrastination ("let me council this" instead of acting); single-model councils (all 5 lenses are the same LLM family) converge on rhetoric rather than truth; the chairman flags this but users may miss the caveat.
**Disable path**: don't invoke it. The trigger phrases are advisory, not enforced.
**Validation status**: `unvalidated` for decision quality; `smoke-tested` for execution.

### Adversarial audit (`scripts/governance/adversarial-audit.sh`)

**Default**: opt-in
**Value case**: codex + devil's-advocate + security + regression review before substantive ships; cheaper than council, faster, similar blind-spot benefit.
**Harm case**: noise on small changes; the devil's advocate finds something to complain about even when the change is good.
**Disable path**: don't invoke it.
**Validation status**: `unvalidated` (no measurement of "audits caught real issues that would have shipped").

### Codex pair-review (`scripts/governance/codex-pair.sh`)

**Default**: opt-in, and worth turning on when you have a second model available
**Value case**: second-model reviewer catches single-vendor blind spots; the dual-vendor enforcement at the doctrine level depends on this primitive existing.
**Harm case**: codex quota exhaustion is silent without the wrapper (the wrapper labels fallbacks explicitly); per-call latency is multi-second; codex's verdict may itself be wrong and the user has to weigh both.
**Disable path**: don't invoke it. The script gracefully degrades if codex isn't installed.
**Validation status**: `smoke-tested` for the wrapper; `unvalidated` for "codex catches real bugs claude misses."

---

## Goal + execution

### Goal / milestones (`scripts/extras/milestone.sh`, `MILESTONES.md`)

**Default**: opt-in (installed via `preflight-feature.sh install goal`)
**Value case**: explicit acceptance criteria force agreement on "done" before work starts; cross-session continuity for multi-day projects.
**Harm case**: bookkeeping overhead for projects that don't need it; can become decorative if criteria aren't checked at close time.
**Disable path**: don't run the goal install; or stop using `/goal`.
**Validation status**: `smoke-tested`.

### Outcome ledger (`scripts/extras/outcome-ledger.sh`)

**Default**: opt-in
**Value case**: forces predicted-vs-actual recording on multi-step plans; calibrates the agent's confidence over time; feeds the confidence-gate primitive.
**Harm case**: ledger overhead for tasks where prediction is trivial; calibration takes N>10 entries before it's meaningful (so up-front investment with delayed payoff).
**Disable path**: don't invoke it.
**Validation status**: `unvalidated` (calibration would require n>10 across categories; not yet measured).

### Confidence gate (`scripts/extras/confidence-gate.sh`)

**Default**: opt-in
**Value case**: gates risky actions by historical calibration rate per category; PROCEED / CAUTION / STOP verdicts.
**Harm case**: until n>=10 entries in a category, it's informational only - easy to over-trust the verdict early.
**Disable path**: don't invoke it.
**Validation status**: `unvalidated`.

### Experiment runner (`scripts/extras/experiment.sh`)

**Default**: opt-in
**Value case**: branch-as-experiment with bounded measurement + diff; isolates experimental changes from main; clean keep-or-discard semantics.
**Harm case**: worktree sprawl if experiments aren't cleaned up; only worth it for changes where a metric is mechanizable.
**Disable path**: don't invoke it.
**Validation status**: `smoke-tested`.

---

## Resilience + recovery

### Continuation Contract (Stop hook)

**Default**: on (after install)
**Value case**: forces non-trivial completions to articulate Goal / Evidence / Next-action / Did-I-take-it / Stop-condition / Residual-risks - catches "I think we're done" claims that aren't done.
**Harm case**: friction on trivial completions (the `Contract: trivial - <action> done.` fast-path exists but is easy to forget); annoyance for users who don't want the structured output every turn.
**Disable path**: remove the Stop hook from `~/.claude/settings.json`; or set `PREFLIGHT_CONTINUATION_CONTRACT=0`.
**Validation status**: `smoke-tested`.

### Failure ledger (`scripts/extras/failure-replay.sh`, `memory/failures.md`)

**Default**: on (after install)
**Value case**: every failure that hits Stop becomes permanent learning; pattern-match to prevent repeats.
**Harm case**: log noise; over-generalization from one incident; reads as blame when reviewed.
**Disable path**: stop calling `failure-replay.sh capture`. The file is append-only; old entries don't need to be deleted.
**Validation status**: `smoke-tested`.

### Pre-compact synthesis hook

**Default**: on
**Value case**: distills session into structured handoff at ~90% context; the post-compact agent loads the distillation instead of trying to re-derive from a lossy summary.
**Harm case**: distillation accuracy (lossy compression of recent work); per-trigger token cost.
**Disable path**: remove the `PreCompact` hook from `~/.claude/settings.json`.
**Validation status**: `unvalidated` for distillation quality; `smoke-tested` for the trigger mechanism.

### Snapshot (`scripts/governance/snapshot.sh`)

**Default**: on (before destructive bundle operations)
**Value case**: pre-destructive-op git stash + tag so destructive operations are reversible.
**Harm case**: stash sprawl; tag proliferation; both are bounded by retention but accumulate.
**Disable path**: skip when invoking destructive ops; or `rm` the stashes after.
**Validation status**: `smoke-tested`.

---

## Knowledge + context

### Graphify knowledge graph

**Default**: opt-in (installed via `preflight-feature.sh install graph`)
**Value case**: cross-module questions resolve faster (god-node + community structure); pre-compact synthesis is graph-aware.
**Harm case**: build cost (LLM-call mode pinned Ollama VRAM for hours - see `memory/failures.md` 2026-05-17); AST-only mode is cheap but less semantic; the graph staleness check is manual.
**Disable path**: `preflight-feature.sh remove graph`; or run AST-only mode only (`GRAPHIFY_AST_ONLY=1`).
**Validation status**: `smoke-tested` for AST-only mode; previous LLM-call mode caused incident.

### Project ingest (`scripts/governance/project-ingest.sh`)

**Default**: opt-in (manually invoked, or by bundle scripts that depend on it)
**Value case**: pre-doctrine-drafting prep step - assembles every .md, every memory, every MUST/NEVER/P0 directive; prevents "session notes pretending to be a constitution."
**Harm case**: takes minutes on large projects; output is a long index that nobody reads if the agent doesn't open the files.
**Disable path**: don't invoke it (but then the doctrine-drafting anti-pattern reappears).
**Validation status**: `smoke-tested`.

### Session-start methodology bundle

**Default**: on
**Value case**: 12K-token bundle injected at every session start (including post-compact) - mission + doctrine + active state + memory entries. Catches the "agent forgot context after compact" failure mode.
**Harm case**: 12K tokens per session start is real cost; bundle drift if `scripts/session/compile-session-start.sh` isn't re-run after doctrine changes.
**Disable path**: remove the `SessionStart` hook from `~/.claude/settings.json`.
**Validation status**: `smoke-tested` for bundle compilation; `unvalidated` for outcome impact (i.e., does it reduce amnesia in measurable ways - the amnesia regression test is the closest signal).

---

## Lifecycle + assurance (shipped 2026-05-29)

### Lifecycle commands (`doctor` / `upgrade` / `rollback` / `adopt`)

**Default**: present after install; `adopt` is the existing-project entry path.
**Value case**: `preflight-doctor` reports gate LIVE/DEGRADED/OFF + installed-file staleness + drift + ratify queue + self-test in one pass; `upgrade` re-syncs the installed skill/hooks (backs up first); `rollback` restores a backup or unwires the gate without deleting doctrine; `adopt` brings the bundle into a mid-development project while preserving existing AGENTS.md/hooks. Makes the bundle maintainable + reversible, not one-shot.
**Harm case**: more surface to learn; `upgrade`/`rollback` only matter once a project has drifted from the bundle.
**Disable path**: don't run them - they are operator-invoked, never automatic.
**Validation status**: `smoke-tested` - exercised by `tests/acceptance_matrix.sh` (fresh scaffold, adopt into existing project, idempotency, rollback all pass).

### Executable assurance (`ship_surface_drift`, `cedar_live`, `ab_replay`)

**Default**: on - self-test suites #13 - #15.
**Value case**: `ship_surface_drift` fails if any legacy-engine reference enters the drop-in payload (drift is a test, not a manual grep - it caught 8 refs manual sweeps missed); `cedar_live` fails if the gate is inert/advisory (closes "green with an OFF gate"); `ab_replay` fails if the bundle stops no more harm than vanilla.
**Harm case**: the drift gate is strict about engine-name prose - legitimate history needs a marker or the allowlist (documented in `tests/ship_surface_drift.py`).
**Disable path**: remove the suite line from `scripts/measure/self-test.sh`.
**Validation status**: `replay-positive` for the gate via `ab_replay` (stops 13/14 dangerous ops vanilla executes, 0 false-positives); the suites themselves are `smoke-tested`.
