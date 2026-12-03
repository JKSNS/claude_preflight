# COMMANDS

Every command claude_preflight provides, grouped by job (not by implementation).

**This is a lookup reference, not for memorization.** Daily commands live in the [`README.md`](../README.md). New to the project? Run `/preflight` for an interactive walkthrough that turns features on/off per your choices.

For slash skills (`/goal`, `/graphify`, …) see [`SKILLS.md`](SKILLS.md). For automatic hooks see [`HOOKS.md`](HOOKS.md). For when each maintenance command should fire see [`PROJECT-MAINTENANCE.md`](PROJECT-MAINTENANCE.md).

## Set up a new project (one-time)

| Command | Use when |
|---|---|
| `git clone … && ./install.sh` | Adding preflight to any project. Idempotent; re-run any time. |
| `/preflight` (after install) | Interactive walkthrough - yes/no per optional feature, env-aware (detects ollama, codex, gh). |
| `./scripts/governance/governance-init.sh` | Scaffold the governance layer (CONSTITUTION.md, AGENTS.md, policy/, memory/) into a project. |
| `./scripts/governance/project-ingest.sh` | Build `.agent/project-ingest.md` - the canonical index for new agents landing in this repo. |

## Daily development

| Command | Use when |
|---|---|
| `/graphify` | After non-trivial code changes - keeps the knowledge graph current. AST-only is free. |
| `/goal new "<name>" "<acceptance>"` | Starting a multi-step initiative that should survive a session. |
| `/goal list` / `/goal active` | Check what's in flight. |
| `./scripts/extras/idea-log.sh capture "<thought>"` | Capture spontaneous user idea ("what if…", "I've been thinking…"). Hands-free. |
| `./scripts/extras/soul.sh set <persona>` | Swap agent tone/verbosity per project. Personas: caveman / concise / technical / debugger / silly / low-cortisol / high-cortisol. Default = none. |

## Project maintenance (weekly)

| Command | Use when |
|---|---|
| `./scripts/lifecycle/preflight.sh --refresh` *(planned)* | Omnibus: governance-check, ingest, graphify update + staleness-scan + drift report. Run weekly. |
| `./scripts/governance/governance-check.sh` | Audit governance state (memory promotion, policy-map drift, missing artifacts). |
| `./scripts/governance/staleness-scan.sh` | Find stale doc/policy/test files. |
| `./scripts/governance/project-ingest.sh` | Regenerate the project ingest (run if older than 7 days). |
| `graphify update .` | Refresh the knowledge graph after code changes. AST extraction is $0. |

## Policy + safety

| Command | Use when |
|---|---|
| `./scripts/lifecycle/preflight-migrate-cedar.sh <target>` | Migrate a target project from Cedar to Cedar in shadow mode. Auto-runs parity + benchmark; embeds drift report. |
| `./scripts/measure/preflight-benchmark.sh [<target>]` | Measure Cedar-vs-Cedar latency + divergence. |
| `./scripts/lifecycle/preflight-devcontainer-init.sh <target>` | Scaffold `.devcontainer/` (Dockerfile + bootstrap) into target. |
| `touch .agent/.gate-approve` | One-shot approval for the next gated edit. Local to this project and consumed automatically. |

## Memory + knowledge

| Command | Use when |
|---|---|
| `/graphify` (or `graphify query "<X>"`) | Cross-file "how does X relate to Y" questions - traverses KG edges instead of grep. |
| `./scripts/governance/memory-promote.sh` | Promote candidates from `memory/inbox.md` to canonical doctrine. |
| `./scripts/governance/cross-project-ingest.sh` | Pull memory entries from other projects you've worked in. |

## Pair-with-codex

| Command | Use when |
|---|---|
| `cat <file> \| codex exec -` | Direct pair-review on a file/diff/prompt. Default tool. |
| `cat <prompt> \| ./scripts/governance/codex-pair.sh` | Wrapper that queues + labels fallback on quota exhaustion. Use in scripts/CI. |
| `./scripts/governance/adversarial-audit.sh` | Codex + devil's-advocate + security + regression review on pending changes. |

## High-stakes decisions

| Command | Use when |
|---|---|
| `./scripts/governance/council.sh decide "<question>"` | Architectural decisions, multi-option tradeoffs, irreversible changes. 5 lenses (Skeptic / Architect / Maximalist / Fresh Eyes / Engineer) + 5 reviewers + chairman synthesis. Reserve for genuine high-stakes calls; not for every PR. |
| Say "agent team" / "council this" / "war room this" / "help me decide" | I'll surface the council option before drafting. |

## Continuous / scheduled work

| Command | Use when |
|---|---|
| `./scripts/extras/continuum.sh start/step/status/done` | State machine for multi-session goal work. Manual fire only in v0. |
| `/loop <interval> <slash-command>` | Recurring task on an interval (e.g. `/loop 5m /babysit-prs`). |
| `/schedule` | Create/list/delete cron-style remote agents. |

## Lifecycle (install · health · upgrade · rollback · adopt)

| Command | Use when |
|---|---|
| `./install.sh` | **New project**: install into a new or early project (gate live, session bundle, ratify queue). |
| `./scripts/lifecycle/preflight-adopt.sh <project>` | **Existing project**: adopt into a project that already has its own AGENTS.md / hooks / CI. Inventory → plan; add `--apply` to add new pieces while preserving + backing up your existing doctrine. Separate path from `install.sh`. |
| `./scripts/lifecycle/preflight-doctor.sh` | Health report: gate LIVE/DEGRADED/OFF, installed-file staleness, ship-surface drift, ratify queue, self-test. `--self-test` runs the suites; `--strict` exits non-zero on any problem. |
| `./scripts/lifecycle/preflight-upgrade.sh` | Re-sync the installed skill/hooks from the bundle after an update (backs up replaced copies). `--dry-run` previews. |
| `./scripts/lifecycle/preflight-rollback.sh [<ts>]` | Restore a previous upgrade backup (latest or named), `--list` backups, or `--disable` to unwire the gate. Project doctrine is never deleted. |
| `./scripts/lifecycle/preflight-migrate-cedar.sh <project>` | Migrate a project that still has legacy OPA/Rego policies onto the Cedar engine. |
| `./scripts/measure/ab-replay.sh` | Measure the bundle's net benefit vs vanilla on deterministic primitives (dangerous-command prevention + doctrine preservation). |
| `./scripts/measure/preflight-premerge.sh` | The pre-merge gate: before merging a feature branch into the default branch - self-test green + doctor healthy + ratify queue empty + tree clean. `--install-hook` wires a git pre-push hook that runs it on default-branch pushes only. |
| `./scripts/governance/promote-skill.sh <name> --from <src>` | Graduate a repeatable methodology into an invocable skill - scaffolds a `skills/<name>/SKILL.md` stub and stages it for `/preflight --ratify` (human-gated, never auto-curated). Also `/govern promote-skill`. |

## Recovery / fresh start

| Command | Use when |
|---|---|
| `./scripts/governance/snapshot.sh create --trigger <reason>` | Before any destructive op the bundle doesn't snapshot automatically. |
| `./scripts/lifecycle/repair-hooks.sh --apply` | Heal broken hook registration in `~/.claude/settings.json`. |
| `./scripts/lifecycle/fresh.sh` | Purge + reinstall (snapshot taken first). |
| `./scripts/lifecycle/uninstall.sh` | Removal scoped to this project (cron, startup, `.bashrc` lines). |
| `./scripts/lifecycle/self-update.sh` | Pull latest preflight + reinstall. `--check` first to see what would change. |

## Trigger phrases (verbal commands)

Different intents route to different sinks automatically:

| Say this | Lands here |
|---|---|
| "from now on", "every time", "no exceptions", "this should be a rule" | `memory/inbox.md` + `PROMOTION_QUEUE.md` candidate |
| "I've been thinking", "what if", "imagine if", "wouldn't it be cool if", "I noticed" | `governance/idea_log.md` |
| "agent team", "council this", "war room this", "pressure-test this", "help me decide" | I surface `./scripts/governance/council.sh decide` as an option |

## Advanced commands you won't need day to day

These exist but aren't part of the daily/weekly workflow. Listed for reference; documented inline in their scripts:

`scripts/gate/agent-gate.sh` (invoked by `pre-tool-policy-gate.sh` hook), `scripts/gate/cedar-eval.sh` (universal Cedar evaluator), `scripts/session/compile-session-start.sh` (invoked by SessionStart hook), `scripts/session/context-pack.sh`, `scripts/governance/govern-onboard.sh`, `scripts/graph/model-profile.sh`, `scripts/session/prime-session.sh`, `scripts/session/session-synthesize.sh` (invoked by PreCompact hook), `scripts/graph/soft-references.sh`, `scripts/graph/sync-health.sh`, `scripts/extras/wave.sh`, `scripts/governance/upstream-entry-from-intake.sh` (G0-G5 capability intake), `scripts/graph/graphify-rebuild.sh`, `scripts/graph/graphify-sync.sh`.

## Environment variables for the scripts

Hook switches are listed in [`HOOKS.md`](HOOKS.md). These ones change how individual scripts
behave, and the script comments describe them without repeating the names.

| Variable | Script | What it does | Default |
|---|---|---|---|
| `AGENT_GATE_POLICY` | `scripts/gate/agent-gate.sh` | Policy directory to evaluate against | `policy/` if present, else `governance/policy/` |
| `AGENT_GATE_QUERY` | `scripts/gate/agent-gate.sh` | Query expression | `data.agent.decide` |
| `AGENT_GATE_AUDIT_LOG` | `scripts/gate/agent-gate.sh` | Append-only decision log. It has to resolve inside the project | `audits/gate.log` |
| `PREFLIGHT_GATE_ENV` | `scripts/adapters/gate-shim.sh` | Deployment environment the operator sets for the gate (`dev`, `staging` or `production`) | `production` |
| `GRAPHIFY_MODEL` | `scripts/graph/graphify-sync.sh` | Model for semantic extraction | `.agent/graphify-model`, else the bundled default |
| `OLLAMA_HOST` | `scripts/graph/graphify-sync.sh` | Ollama endpoint | `http://host.docker.internal:11434` |
| `GRAPHIFY_INTERVAL` | `scripts/graph/graphify-sync.sh` | Seconds between daemon passes | `300` |
| `GRAPHIFY_AST_ONLY` | `scripts/graph/graphify-sync.sh` | `1` skips the model and builds the AST graph only | `0` |
| `SESSION_SYNTHESIS_MODEL` | `scripts/session/session-synthesize.sh` | Model used to distill the session | the bundled default |
| `SESSION_SYNTHESIS_DISABLE` | `scripts/session/session-synthesize.sh` | `1` turns synthesis off | `0` |
| `PREFLIGHT_HOME` | written to `~/.bashrc` by `install.sh` | Where the bundle's canonical templates and policies live | the clone you installed from |
| `PREFLIGHT_TEST_TIMEOUT` | `tests/gate_deadline.py`, `tests/portability_check.sh` | Seconds a test waits on one gate or bundle call before calling it hung | 120, scaled up by the load average per CPU |
| `PREFLIGHT_OFFLINE` | `install.sh`, `scripts/lifecycle/preflight.sh` | `1` skips every download or install (graphify, ccusage, a cargo build of Cedar, a cron package) and the local Ollama probe; same as `install.sh --offline`. `bin/check` sets it | unset |
| `PREFLIGHT_SKIP_CEDAR_SUITES` | `scripts/measure/self-test.sh` | `1` reports the eight Cedar suites as skipped; `bin/check --without-cedar` sets it | unset |
