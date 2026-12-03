# Portability map

What in this bundle is Claude-Code-specific vs agent-agnostic. The agnostic parts can ride into any agent runtime (Cursor, Cline, Aider, Continue, Hermes-Agent, OpenCode, custom) with minor adapter work. The specific parts need to be re-implemented or wrapped per runtime.

This doc is a map, not adapters. Adapter implementations live one level down and are out of scope here.

## Agent-agnostic layer (zero or minimal change to port)

These primitives operate on filesystems, processes, and policies - not on any specific agent's API surface. They run as scripts the agent invokes, and as files the agent reads.

| Primitive | Where it lives | What it does | What a porter changes |
|---|---|---|---|
| Constitution / AGENTS.md doctrine | `governance/CONSTITUTION.md`, `AGENTS.md`, `ANTI_PATTERNS.md`, `INTERACTION_STANDARDS.md` | Prose rules the agent reads at session start | Nothing about content. The READING mechanism differs per agent (Cursor uses `.cursorrules`, Cline uses `.clinerules`, Hermes uses `~/.hermes/AGENTS.md`). Provide a one-shot copy/link script. |
| Cedar policy gate | `governance/governance/policy/cedar/*.cedar`, `governance/policy/cedar/`, `scripts/gate/agent-gate.sh` | Stateless JSON-in, JSON-out policy evaluator | Whatever the host agent uses for pre-tool-call hooks. Map the host's hook payload to `agent-gate.sh --from-tool-call` shape. |
| Idea log + promotion queue | `scripts/extras/idea-log.sh`, `governance/idea_log.md`, `governance/PROMOTION_QUEUE.md` | Markdown-based capture + lifecycle | Agent-agnostic. Only the TRIGGER (which prompts get captured) differs per runtime - needs a per-host hook. |
| Outcome ledger + confidence gate | `scripts/extras/outcome-ledger.sh`, `scripts/extras/confidence-gate.sh` | JSONL ledger + verdict | Agent-agnostic. |
| Failure ledger | `scripts/extras/failure-replay.sh`, `memory/failures.md` | Append-only markdown ledger | Agent-agnostic. The Stop-hook trigger varies per host. |
| Self-test runner | `scripts/measure/self-test.sh`, `tests/*.py`, `tests/*.sh` | Test orchestration | Agent-agnostic. |
| Council + adversarial audit | `scripts/governance/council.sh`, `scripts/governance/adversarial-audit.sh` | Multi-lens decision artifact | Mostly agent-agnostic. The Stage 1+2+3 dispatch uses the host's subagent mechanism - see "host hook surface" below. |
| Codex pair-review | `scripts/governance/codex-pair.sh`, `scripts/governance/dual-vendor-check.sh` | External LLM call via codex CLI | Agent-agnostic if codex CLI is installed on the host. |
| Snapshot | `scripts/governance/snapshot.sh` | git stash + tag | Agent-agnostic. |
| Project ingest | `scripts/governance/project-ingest.sh` | Filesystem walk producing an index doc | Agent-agnostic. |
| Graphify | `scripts/graphify-*.sh`, `graphify-out/` | KG build + query (AST-only mode is safe; LLM-call mode requires inference endpoint) | Agent-agnostic if `graphify` CLI is installed. |
| Experiment runner | `scripts/extras/experiment.sh` | Branch-as-experiment + measure | Agent-agnostic. |
| Goal / milestones | `scripts/extras/milestone.sh`, `MILESTONES.md` | Acceptance-criteria-based milestone tracking | Agent-agnostic. |

**Net**: most of `scripts/` and `governance/` ports cleanly.

## Claude-Code-specific layer (significant adapter work to port)

These primitives ride on Claude Code's specific surface. To use them in another runtime, the same FUNCTION needs a different IMPLEMENTATION.

| Primitive | Claude Code surface | Why specific | Per-host equivalent |
|---|---|---|---|
| SessionStart bundle injection | `hooks/session-start-prime.sh` + `SessionStart` hook in `~/.claude/settings.json` | Hook trigger is Claude Code-defined event | Hermes: AGENTS.md auto-loaded; Cursor: `.cursorrules`; Cline: workspace context; custom: prepend to system message at session init |
| Pre-tool-call policy gate | `hooks/pre-tool-policy-gate.sh` + `PreToolUse` hook | Hook trigger is Claude Code-defined event; payload is Claude Code-shape | Hermes: tool-call interceptor in `model_tools.py:handle_function_call`; Cursor: extension API; Aider: pre-commit-style scripts |
| Pre-compact synthesis | `hooks/pre-compact-synthesize.sh` + `PreCompact` hook | Compaction is a Claude Code concept; not all hosts have it | Hermes: `agent/conversation_compression.py` has its own; map ours to fire on Hermes' compression boundary |
| Stop-hook continuation contract | `hooks/stop-continuation-contract.sh` + `Stop` hook | Hook trigger is Claude Code-defined event | Hermes: turn-end callback; Cursor: response callback; Cline: similar |
| UserPromptSubmit auto-capture | `hooks/user-prompt-track.sh` + `UserPromptSubmit` hook | Hook trigger is Claude Code-defined event | Hermes: gateway message handler; messaging-platform-agnostic capture |
| Auto-memory layer (`~/.claude/projects/<slug>/memory/`) | Claude Code native - the bundle reads/writes a Claude-defined path | Path + format owned by Claude Code | Hermes: `~/.hermes/memory/` with its own format. Cursor / Cline: no native auto-memory; the bundle's `governance/MEMORY.md` is the portable equivalent. |
| Skills (`SKILL.md` + `Skill` tool) | Claude Code's skill system, including `/skill-name` invocation | Discovery mechanism is Claude Code-specific | Hermes: skills under `~/.hermes/skills/<name>/SKILL.md` with similar layout (the agentskills.io standard); Cursor: no direct equivalent - model commands instead |
| TaskCreate / TaskUpdate / TaskList | Claude Code Task tool | Tool API is Claude Code-specific | Hermes: kanban plugin; Cursor: no equivalent; the bundle's `MILESTONES.md` + `TODO.md` files are the portable storage that should mirror the tool's state |
| Subagent invocation (`Agent` tool) | Claude Code's subagent system with named agent types | Tool API is Claude Code-specific | Hermes: `agent.subagent` module; Cursor / Cline: no native; would need a custom dispatcher script |
| Plan mode + ExitPlanMode | Claude Code's plan-mode toggle | Mode concept is Claude Code-specific | Hermes: explicit "plan only" turn pattern; Cursor: edit-vs-chat distinction |
| ScheduleWakeup / CronCreate / CronList | Claude Code's scheduling tools | Tool API is Claude Code-specific | Hermes: `cron/` subsystem with its own scheduler; OS-level cron as fallback |

**Net**: hooks + tool-API integrations are where the porting cost lives. Most of the porting is mechanical: re-implement the trigger, map the payload shape, keep the body logic identical.

## Host-hook surface (what an adapter needs to provide)

For another runtime to host this bundle, it must implement these hook points. Pseudo-API:

```
hostHook(SessionStart)   → bundle.compileSessionStart() | inject as system context
hostHook(PreToolUse, ...)→ bundle.agentGate(toolCall)    | return allow / deny / require_approval
hostHook(PreCompact, ...)→ bundle.preCompactSynthesize() | write handoff to .agent/
hostHook(Stop, ...)      → bundle.continuationContract() | enforce contract or fast-path
hostHook(UserPromptSubmit, prompt) → bundle.logPrompt() + bundle.triggerCapture(prompt)
hostHook(PostToolUse, ...)→ bundle.outcomeLedger.maybeUpdate()
```

Per-host integration libraries (not yet built, design only):
- `adapters/claude-code/` - the current implementation (everything in `hooks/`)
- `adapters/hermes/` - Python entry points calling out to `scripts/`
- `adapters/cursor/` - VS Code extension manifest + glue
- `adapters/cline/` - workspace-level config + scripts

## Where doctrine and runtime mix (gotchas)

A few primitives appear agent-agnostic yet depend on host-specific behavior:

- **Continuation Contract** - the doctrine prose is portable, but the Stop-hook enforcement is host-specific. Without the hook, the doctrine becomes optional in practice.
- **Policy gate's `require_approval` verdict** - the verdict is portable, but the `touch .agent/.gate-approve` marker mechanism assumes a specific tool re-issue pattern. Some hosts don't re-issue; they just fail. Adapter must map.
- **Pre-compact synthesis** - useful only on hosts that have a context limit and a compaction event. Hermes does context compression but at different boundaries.
- **Subagent council dispatch** - the council script stages 11 prompts to disk and waits for the host to drive subagents. Hosts without a subagent mechanism need either a parallel-process driver or to invoke an external LLM directly.

## Adoption shape per host (sketched)

If we ever ship adapters, the maturity model would be:

1. **Read-only port**: doctrine + scripts + memory files installable; the host agent reads them but no automated hooks. Manual self-test runner only. Useful for evaluation.
2. **Hooked port**: hooks wired into the host's event surface - gate fires, contract enforced, capture happens. Most of the value-add lands here.
3. **Native port**: bundle primitives surfaced as host-native commands (e.g., Hermes slash commands like `/council`, `/goal`, `/snapshot`). UX matches host conventions.

For Hermes specifically: the AGENTS.md format aligns directly, SOUL.md persona pattern aligns (Hermes uses the same filename), and the codex runtime is already wired. The biggest gap is `~/.claude/projects/<slug>/memory/` → `~/.hermes/memory/` mapping for auto-memory.

## What this doc is NOT

- An implementation. Adapter code does not exist yet.
- A timeline. Porting is a "when there's demand" effort, not on a roadmap.
- A claim that the agnostic layer has been TESTED in non-Claude-Code hosts. It has not. Marking something "agent-agnostic" means "no obvious Claude-Code coupling in the code"; it does not mean "verified to work on Cursor."

The A/B validation protocol (see `scripts/extras/ab-validate.sh`) measures Claude Code preflight vs vanilla Claude Code. Cross-host A/B is Phase 3+ at earliest.

## Status

- Drafted 2026-05-22 per codex item 1.1 of `.agent/codex-backlog-review-2026-05-21.md`.
- Codex-approved as doc-only deliverable; no adapter implementation in this round.
- Updates required when: a new primitive lands that doesn't fit the existing buckets; OR a host-adapter ships and reveals an unanticipated coupling.
