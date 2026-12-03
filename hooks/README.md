# hooks/

The eleven Claude Code lifecycle hook scripts that this bundle installs onto your machine.

## Why this folder exists

Everything else in claude_preflight is advice. A constitution, an AGENTS.md, a Cedar policy set
and a knowledge graph are all just files an agent may or may not read. Hooks are the only part of
the bundle the *runtime* executes whether or not the model cooperates, so they are where
enforcement happens.

Concretely: `scripts/gate/cedar-eval.sh` can decide that a command is forbidden, but Cedar has no way
to stop a tool call on its own. `pre-tool-policy-gate.sh` is the thing Claude Code runs before
every tool call, and its exit code 2 is what halts the call. Without a PreToolUse hook registered,
the policy engine is a linter with no teeth. The same asymmetry holds for anti-forgetting: the
SessionStart and PreCompact hooks are the only points at which context can be re-injected without
the model choosing to.

`install.sh` copies these scripts to `~/.claude/hooks/` and registers ten of them in
`~/.claude/settings.json`. That file is global, so the hooks fire in every Claude Code session on
the machine. Each script is written to no-op quickly in projects that have not adopted preflight
(no `scripts/gate/agent-gate.sh`, no `policy/` directory, no `COMPLETED.md`, and so on).

## What is here

| File | Trigger | What it does | Load-bearing? |
|---|---|---|---|
| `pre-tool-policy-gate.sh` | `PreToolUse:*` | Normalizes the tool payload, calls `scripts/gate/agent-gate.sh`, exits 2 on deny. Prints a preview of the blocked write or command so you are never asked to approve a blank check. Consumes `.agent/.gate-approve` only when an approval was used. | Yes. This is the gate. |
| `pre-bash-firewall.sh` | `PreToolUse:Bash` | Fast regex deny for a short list of catastrophic commands (`rm -rf /`, `mkfs`, `dd of=/dev/sd*`, base64-pipe-to-shell). Normalizes `${IFS}` and quoted spans first. | Yes, though Cedar catches most of it too. |
| `protect-critical-files.sh` | `PreToolUse:Edit\|Write` | Denies writes to secret-shaped basenames (`.env`, `id_*`, `*.pem`, `*.key`, `credentials.*`). Anchored, so `.env.example` and `tests/fixtures/test.key` pass. Fails closed on malformed JSON. | Yes. |
| `session-start-prime.sh` | `SessionStart` (startup, resume, clear, compact) | Runs `scripts/session/compile-session-start.sh` and appends a briefing: an R/A/K checklist, an at-a-glance table (tier, open findings, KG size, gate status), and the head of the constitution. Capped at 8000 chars. | Yes, for the anti-forgetting claim. |
| `pre-compact-synthesize.sh` | `PreCompact` | Structural extraction from the live transcript into `.agent/last-session-handoff.md`: files touched, open blockers, last Continuation Contract, matching knowledge-graph communities. Then kicks off memory promotion in the background. | Yes, same reason. |
| `post-write-lint.sh` | `PostToolUse:Edit\|Write` | Parses the file that was just written (Python, JSON, YAML, TOML, bash, Markdown fence balance) and warns on stderr. Never blocks; PostToolUse fires after the write. | No, but cheap. |
| `post-edit-quality.sh` | `PostToolUse:Edit\|Write` | Runs `ruff` or `prettier` on the edited file, but only if the project already has a config for that formatter. | No. |
| `stop-continuation-contract.sh` | `Stop` | If the last assistant turn claims completion without the six-field Continuation Contract, returns `{"decision":"block"}` with the missing fields. Fails open on any error. | No. Opinionated. |
| `stop-completed-append.sh` | `Stop` | When a full contract is present, appends a dated entry to `COMPLETED.md`. Deduped by message hash. Does nothing if `COMPLETED.md` is absent. | No. Opinionated. |
| `user-prompt-track.sh` | `UserPromptSubmit` | Appends every prompt to `SESSION_LOG.md`, truncated to 200 chars, profanity replaced, tagged with a crude regex sentiment label. | No. Personal preference. |
| `post-edit-codex-review.sh` | `PostToolUse:Edit\|Write` | Sends the file's diff to the `codex` CLI for review and writes the result to `audits/codex-auto-*.md`. Debounced per file, skips docs, runs in the background. **Not registered by `install.sh`.** | No. Opt-in. |

## Do you need this folder?

If you want the policy gate to do anything, yes. Delete `pre-tool-policy-gate.sh` and Cedar
becomes a test-suite exercise. Delete `session-start-prime.sh` and `pre-compact-synthesize.sh` and
the coherence layer stops being automatic.

The rest is subtractable. The bottom four rows of the table are house habits, not requirements:

- **The Continuation Contract** (`stop-continuation-contract.sh`) forces a specific six-field
  self-report shape. Remove the entry from `~/.claude/settings.json`, or set
  `CONTINUATION_CONTRACT_DISABLE=1`, if you find it noisy.
- **`COMPLETED.md` and `SESSION_LOG.md`** are journals the owner likes having. Set
  `COMPLETED_LOG_DISABLE=1` and `PROMPT_LOG_DISABLE=1`, or just never create `COMPLETED.md`.
- **Codex auto-review** is off by default deliberately: it shells out to a second vendor's CLI,
  which means your diffs leave the machine. Enable it only if you want that.

## Disabling one hook

Remove its entry from the relevant array in `~/.claude/settings.json`, or set the env var below.
That settings file is strict-class under this project's own rules, so an agent running under the
gate cannot edit it for you. After removing a hook file, `scripts/lifecycle/repair-hooks.sh --apply` drops
the orphaned registration.

| Hook | Env opt-out |
|---|---|
| `pre-tool-policy-gate.sh` | `PREFLIGHT_GATE_DISABLE=1` |
| `pre-bash-firewall.sh` | `PREFLIGHT_UNSAFE=1` |
| `post-write-lint.sh` | `PREFLIGHT_POSTWRITE_LINT=0` |
| `post-edit-codex-review.sh` | `PREFLIGHT_CODEX_AUTO=0` |
| `stop-continuation-contract.sh` | `CONTINUATION_CONTRACT_DISABLE=1` |
| `stop-completed-append.sh` | `COMPLETED_LOG_DISABLE=1` |
| `user-prompt-track.sh` | `PROMPT_LOG_DISABLE=1` |
| `protect-critical-files.sh`, `post-edit-quality.sh`, `session-start-prime.sh`, `pre-compact-synthesize.sh` | none; remove the settings entry |

## Caveats

- `PREFLIGHT_GATE_DISABLE=1` is an environment variable, and an agent can set environment
  variables. On its own it is a convenience switch, not a control. ADR 0010 and
  `scripts/measure/preflight-harden.sh --apply` move the authority to a root-owned
  `/etc/preflight/gate.conf`; until you run that, an agent that wants out of the gate can get out.
- If the `cedar` binary is missing, the gate runs degraded: `cedar-eval.sh` still blocks dangerous
  shell and doctrine/secret writes via its tokenizer, but full policy evaluation is off. You get
  one warning line per session, not a hard failure, because an agent locked out of every tool call
  cannot install its own missing dependency.
- `docs/HOOKS.md` lists a `PREFLIGHT_QUALITY_AUTO=0` opt-out for `post-edit-quality.sh`. That
  variable is not implemented in the script; the table above is accurate.
- These hooks are global, not per-project. They run on every tool call in every repo on the
  machine. The no-op paths are short, but the cost is not zero.
- Behavior is covered by `tests/post_write_lint_check.sh`, `tests/privilege_separation_check.py`,
  `tests/portability_check.sh` and `tests/install_smoke.sh`. Hook *registration order* is not
  tested; see the ordering note at the end of `docs/HOOKS.md`.
