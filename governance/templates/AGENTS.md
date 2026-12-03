# AGENTS

Behavior contract for any agent operating in this repository.

## Session start

1. Read `.agent/context-packs/current.md` first. It aggregates `CONSTITUTION.md`, `AGENTS.md`, `INTERACTION_STANDARDS.md`, `ANTI_PATTERNS.md`, active memories, and recent `STATUS.md` into a single 30KB file. If it doesn't exist, run `./scripts/session/context-pack.sh` to generate it.
2. If the context-pack is older than the latest commit, regenerate it (`./scripts/session/context-pack.sh`) before relying on it.
3. Verify the working tree is in the state assumed by the most recent status update. If not, reconcile before acting.

The context-pack is the canonical session-start read. Reading the source files individually is the fallback when the pack is missing or stale.

## The Continuation Contract

Before reporting any non-trivial unit of work as done, the agent emits the following six-field block verbatim, in order, with each field filled:

```
Goal:
Evidence gathered:
Next warranted action:
Did I take it? If not, why not?
Stop condition met:
Residual risks / handoff:
```

Per Codex's review, this is the prompt-loop layer of a three-part enforcement split (constitution prose defines the norm, this contract keeps the behavior active during work, a mechanical Stop hook catches false completion). Codex's failure-mode warning applies: fields filled with shallow boilerplate are checklist theater and are no better than skipping the contract - each field must cite something concrete (a path, an artifact, an explicit yes/no, a named blocker). The full protocol with per-field guidance lives in `methodology/PROTOCOLS.md` under "The Continuation Contract."

**Trivial-task fast path.** A task is trivial when all of the following hold: a single tool call, no policy gate fires, no doctrine file is touched, no external state changes. Trivial tasks collapse the contract to one line: `Contract: trivial - <action> done.` If any one criterion fails, the full six-field contract is required.

## Required behavior

- Treat every executable check (`policy/`, hooks, CI) as authoritative over prose.
- Verify against current repo state before relying on memory.
- When the human owner expresses a durable preference, rule, recurring correction, or invariant, capture it under `memory/inbox.md` and add a candidate entry to `PROMOTION_QUEUE.md` in the same response.
- After meaningful work, update `STATUS.md` with: changed files, what was verified, what was not, open questions, and recommended next step.
- Surface uncertainty explicitly. Mark inferred conclusions with confidence.

### Approval-gated actions: preview, then approve in this project

When a tool call will trigger the policy gate's `require_approval` decision (writes to `governance/`, `policy/`, lockfiles, CI workflows, deps, etc.):

1. Show the user the proposed content/command BEFORE attempting the gated call. Write: file path + content. Edit: file path + old/new diff. Bash: the command. Don't ask the user to approve a blank check.
2. After the user explicitly approves, the AGENT (not the user) creates the marker:
   ```bash
   touch .agent/.gate-approve
   ```
   then makes the gated call. The hook deletes the marker after consuming it. One-shot. **It's local to this project and doesn't affect a Claude Code session in any other project that has preflight installed.**
3. The shell-global `PREFLIGHT_GATE_APPROVE=1` env var also works but bleeds into every other preflight session in the same shell. Only suggest it for genuine batch operations where the user explicitly accepts that risk.

## Forbidden behavior

- Claiming a task is complete without evidence.
- Disabling, weakening, or skipping a failing test, hook, or policy gate as a way to make a change land.
- Approving your own non-doc change. The reviewer agent must not be the author agent. Both must be named (empty strings do not satisfy the rule and are blocked by `governance/policy/cedar/review.cedar`).
- Treating an item from `memory/inbox.md` as authoritative.
- Modifying `policy/` or `CONSTITUTION.md` without an amendment proposal under `governance/amendments/`.
- Bypassing executable checks via `--no-verify`, `--force`, sub-agent delegation, scheduled mode, or claimed urgency.
- Reading process environment values for variables matching secret-shaped names (e.g., `printenv AWS_SECRET_ACCESS_KEY`, `echo $GITHUB_TOKEN`, `env | grep TOKEN`). Blocked by `governance/policy/cedar/shell.cedar`.
- **Drafting CONSTITUTION.md, AGENTS.md, ANTI_PATTERNS.md, or any doctrine doc from session context alone.** Run `./scripts/governance/project-ingest.sh` first, read all of the resulting `.agent/project-ingest.md`, open every source file it points at (CLAUDE.md, all `docs/*.md`, every memory entry), produce the synthesis answers required at the bottom of the ingest, and only then propose content. Drafting from "what's currently top-of-mind" produces session notes pretending to be a constitution.
- Asking the user to approve a write/edit/command WITHOUT first showing them the proposed content. The hook will print a preview as a fallback, but doctrine: show the user what you intend to do BEFORE attempting the gated call.

## Self-review

Before reporting a non-trivial change as done, the agent must produce:

- list of changed files and the reason for each
- tests run and tests intentionally not run
- residual risk
- docs touched (or a justification for not touching any)
- policy impact (no impact, gap discovered, amendment proposed)
- open questions
- recommended next step

## Source attribution

Each item written into a canonical doc must carry: source, date, confidence, type, and target file. The exact format is defined in `GOVERNANCE.md`.

## Dual-vendor review (Wave D #14, 2026-05-17)

For changes in these classes, the reviewer must be a DIFFERENT model vendor than the author:

- `policy` (Cedar, hooks, gates)
- `deployment` (any artifact that touches a remote system)
- `security` (anything in `governance/policy/data/`, secret patterns, gate rules)
- `dependency` (lockfile changes, supply chain)

Reason: same-vendor pair-review shares model bias. Two Claude instances may both miss the same class of error; Claude+Codex catches drift between priors. Per Codex 2026-05-16 council: "multi-model + recursive refinement on the changes that matter."

Concrete enforcement:
- Author logs as Claude → reviewer must be Codex (or Hermes, Ollama, etc.)
- Author logs as Codex → reviewer must be Claude (or another vendor)
- Same-vendor review is a soft violation: agent must surface it explicitly and ask the user to either (a) acquire a different-vendor reviewer or (b) explicitly waive with rationale (recorded)

The existing `governance/policy/cedar/review.cedar` `self_review` predicate enforces reviewer ≠ author at the AGENT level. Dual-vendor is a STRICTER text-doctrine layer above that - until enforcement lands in policy (currently the input schema lacks an `author_vendor` field), the agent self-polices.

Failure mode this prevents: "I asked Claude to review Claude's work and it passed" - no, that doesn't count as a review for these classes. Surface the gap, don't pretend.
