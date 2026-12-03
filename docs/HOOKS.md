# HOOKS

Every hook claude_preflight ships, what triggers it, what effect it has, and how to opt out.

**11 hooks ship in the repo; `install.sh` registers 10 by default.** The one exception is
`post-edit-codex-review.sh`, which is **opt-in** (not registered by the installer - enable it
manually). README's "Hooks registered: 10" counts the default-registered set; this table lists
all 11 with the opt-in one flagged.

For raw commands see [`COMMANDS.md`](COMMANDS.md). For slash skills see [`SKILLS.md`](SKILLS.md).

## All hooks (10 registered by default + 1 opt-in)

| Hook | Trigger | Effect | Opt-out |
|---|---|---|---|
| `session-start-prime.sh` | `SessionStart` (every session including post-compact resume) | Injects the methodology-genome bundle (≤15K-token cap: mission + design spine + doctrine + binding memory) + per-project briefing. Reads SOUL.md, MILESTONES.md, COMPLETED.md head, memory index, recent files. | Delete entry from `~/.claude/settings.json` (or remove via `./scripts/lifecycle/repair-hooks.sh --apply` after removing the file) |
| `user-prompt-track.sh` | `UserPromptSubmit` (every user message) | Appends one line to `SESSION_LOG.md`: timestamp, sentiment, profanity-stripped text. The "nothing forgotten" audit surface. | Same |
| `pre-bash-firewall.sh` | `PreToolUse:Bash` (every Bash call) | Hard-deny on the small set of destructive patterns (`rm -rf /`, `mkfs`, `dd if= /dev/sd*`). Fast-path before full Cedar eval. | Remove the entry; not recommended |
| `protect-critical-files.sh` | `PreToolUse:Edit/Write` (every Edit/Write call) | Hard-deny on writes to secret-shaped basenames (`.env`, `id_rsa`, `*.pem`, `*.key`, `credentials.*`). Basename-anchored so `.env.example` is allowed. | Remove the entry; strongly not recommended |
| `pre-tool-policy-gate.sh` | `PreToolUse:*` (every tool call) | Full Cedar (default) or Cedar (rollback) policy evaluation via `scripts/gate/agent-gate.sh`. Returns ALLOW / DENY / APPROVAL-REQUIRED. | Set `PREFLIGHT_POLICY_ENGINE=disable`; remove entry for full opt-out |
| `post-edit-quality.sh` | `PostToolUse:Edit/Write` (successful edits) | Auto-format with ruff (Python) / prettier (JS/TS) on the edited file. | Set `PREFLIGHT_QUALITY_AUTO=0`; remove entry to disable |
| `post-edit-codex-review.sh` **(opt-in)** | `PostToolUse:Edit/Write` (successful edits) | Debounced codex pair-review (`codex exec`) on the diff. Only fires when codex is on PATH. **NOT registered by `install.sh`** - add the entry manually to enable. | It's off by default; once added, `PREFLIGHT_CODEX_AUTO=0` disables or remove the entry |
| `post-write-lint.sh` | `PostToolUse:Edit/Write` (successful edits) | Fail-soft delta lint of the edited file - warns on broken JSON / Python / YAML / TOML / bash + unbalanced Mermaid fences (turns "broke it silently" into "broke it, told you now"). Never blocks. Imported from Hermes Agent v0.13.0. | Set `PREFLIGHT_POSTWRITE_LINT=0`; or remove entry |
| `pre-compact-synthesize.sh` | `PreCompact` (approaching context limit) | Parses transcript for files-touched + blockers + last-handoff-block → writes `.agent/last-session-handoff.md` → SessionStart bundle Section 10 surfaces it post-compact. Coarse extraction; no semantic claims. | Remove entry |
| `stop-continuation-contract.sh` | `Stop` (agent ends turn) | Enforces 6-field Continuation Contract on non-trivial completions. EMITS `{"decision":"block"}` if missing. Trivial fast-path: `Contract: trivial - <action> done.` | Remove entry; not recommended (loss of post-turn discipline) |
| `stop-completed-append.sh` | `Stop` (agent ends turn) | Parses agent's response for a What/Why-it-matters/Artifacts shaped block; auto-appends to `COMPLETED.md` with date prefix. | Remove entry |

## The gate-approve marker mechanism

Strict-class files (`governance/CONSTITUTION.md`, `governance/AGENTS.md`, `governance/policy/cedar/*.cedar`, `~/.claude/settings.json`, lockfiles) require explicit human approval before any edit. The mechanism is a one-shot marker file.

### How it works

1. Agent attempts a strict-class edit
2. `pre-tool-policy-gate.sh` returns `APPROVAL-REQUIRED` with reason
3. Agent surfaces the proposed change to the human + asks for approval
4. Human inspects, then types: `touch .agent/.gate-approve`
5. Agent re-attempts the edit; Cedar permits + consumes the marker
6. Next strict-class edit needs a fresh marker

### Per [Class-aware self-approve][1] memory rule

The marker mechanism records human approval; it does NOT bypass it. For ADDITIVE writes (brand-new files in non-strict-class paths), the agent self-approves by `touch`-ing the marker before its own edit - that's compliant because the agent is the author AND the change class is additive-permissible. For MUTATIONS to existing strict-class files, the agent never self-approves; it must surface and wait.

If you find yourself wanting to bypass via env var (`PREFLIGHT_GATE_APPROVE=1`), don't - it bleeds across projects in the same shell. Use the marker file, which only this project reads.

[1]: in agent memory, only applies if you've worked in the project before

## What the hooks DON'T do

- They don't auto-commit (you still run `git commit`)
- They don't auto-push (explicit `git push`)
- They don't auto-merge PRs
- They don't make network calls beyond `codex exec` (and only if you enable post-edit-codex-review)
- They don't read your `.env` files (the gate denies it)

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| "Hook script not found" on session start | install.sh hadn't copied the hook script, but settings.json still references it | `./scripts/lifecycle/repair-hooks.sh --apply` (drops orphan entries) |
| Tool calls hang at the gate | Cedar binary missing (build interrupted) | `cargo install cedar-policy-cli --locked` |
| Every edit prompts for approval | `policy/` files matching strict-class patterns | Expected for strict-class. See [`COMMANDS.md`](COMMANDS.md) gate-approve row. |
| `stop-continuation-contract.sh` keeps blocking | Response missing the 6-field contract | Add the contract OR the trivial fast-path |
| Bundle Section 0 shows "ACTIVE PERSONA" you didn't set | Old SOUL.md left over | `./scripts/extras/soul.sh clear` |

## Hook order

Within a single category (e.g. PreToolUse), hooks run in registration order. Order matters:

1. `pre-bash-firewall.sh` runs FIRST on Bash calls (fast path, catches `rm -rf /` etc.)
2. `protect-critical-files.sh` runs on Edit/Write (catches secret files before any policy)
3. `pre-tool-policy-gate.sh` runs LAST (full Cedar eval; would also catch most of the above, but explicit firewalls are faster + more legible)

Don't reorder unless you understand the consequence. The amnesia regression doesn't enforce order; that's a manual hygiene rule.
