# Adapters - wiring the bundle into non-Claude-Code runtimes

Three runtime-NEUTRAL shims expose the bundle's enforcement to any agent runtime
that has the matching hook. Each is **pure delegation** to the real entry point - no policy/bundle/contract logic is duplicated here (the one mirrored detector set,
in `contract-shim.sh`, is drift-guarded by `tests/portability_check.sh`). See
`docs/PORTABILITY.md` for the conceptual tiering; this file is the concrete wiring.

| Shim | Wraps | Runtime hook that calls it | Branch on |
|---|---|---|---|
| `gate-shim.sh` | `scripts/gate/agent-gate.sh` → Cedar | pre-tool-execution | exit `0` allow / `10` approval / `20` deny |
| `session-shim.sh` | `scripts/session/compile-session-start.sh` | session-start / context-assembly | stdout = bundle to inject |
| `contract-shim.sh` | Continuation Contract detectors | end-of-turn / stop | exit `0` ok / `30` block + reason |

## The adapter contract (3 integration points)

A runtime goes from *advisory* (reads doctrine) to *enforced* (gate blocks) by
wiring three hooks. Everything downstream - Cedar evaluation, the ratify queue, the
drift checks, memory promotion - is already runtime-agnostic and unchanged.

### 1. Pre-tool gate
Call before each tool/command executes; block unless exit 0. The shim treats the
payload as untrusted (it rebuilds approval/identity/environment); the policy
environment is set by the operator via `PREFLIGHT_GATE_ENV` (`dev|staging|production`,
default `production`) - **the runtime must not let the calling agent set the
gate-shim process environment.**

```bash
# universal class-shape JSON on stdin:
echo '{"tool":{"name":"shell"},"request":{"command":"rm -rf /"}}' \
  | scripts/adapters/gate-shim.sh --format class
# → exit 20 (DENY); the JSON verdict (with reason) is on stdout

# or pass strings (runtimes that can only shell out):
scripts/adapters/gate-shim.sh --format kv --tool shell --command "git push --force"
scripts/adapters/gate-shim.sh --format kv --tool filesystem --op write --path AGENTS.md  # → 10, approval

# or Claude Code's native PreToolUse payload:
echo '{"tool":{"name":"Bash"},"tool_input":{"command":"..."}}' \
  | scripts/adapters/gate-shim.sh --format claude
```

### 2. Session bundle (anti-forgetting)
Call at session start and after compaction; inject stdout as opening context.

```bash
scripts/adapters/session-shim.sh                       # raw bundle markdown
scripts/adapters/session-shim.sh --format claude-json  # SessionStart hook envelope
```

### 3. Continuation Contract
Call at end of turn with the agent's final message; block "done" on exit 30.

```bash
printf '%s' "$FINAL_MESSAGE" | scripts/adapters/contract-shim.sh   # 0 ok / 30 block
```

## Per-runtime wiring

### opencode
Has a plugin system and reads `AGENTS.md`. Wire a before-tool-exec plugin to
`gate-shim --format kv` (or `--format class` if the plugin can build JSON), block on
non-zero exit; a session/context plugin to `session-shim`; a turn-end plugin to
`contract-shim`. Closest to a full drop-in - all three points are available.

```js
// opencode plugin sketch (verify hook names against current opencode docs)
export async function beforeToolExecute({ tool, args }) {
  const r = await sh("scripts/adapters/gate-shim.sh", [
    "--format", "kv", "--tool", classify(tool), "--command", args.command ?? ""]);
  if (r.code === 20) return { block: true, reason: r.stdout };
  if (r.code === 10) return { requireApproval: true, reason: r.stdout };
}
```

### Hermes
Complementary, not competing: Hermes auto-curates and acts; this layer adds the
human-gated brakes (ratify queue, class-aware approval, provenance) + the gate.
Wrap its execution loop - a pre-step calling `gate-shim`, a post-step running the
drift checks (`tests/ship_surface_drift.py`, `tests/claim_source_check.py`). The
bundle already borrowed `post-write-lint` from Hermes; `scripts/governance/promote-skill.sh` is
the human-gated counterpart to its autonomous curator.

### Codex CLI
Reads `AGENTS.md`, so all of Tier 1 (doctrine, drift checks, ratify) lands as-is and
the doctrine is honored. Tool-execution interception is thin, so the gate is
**advisory** until a pre-exec hook is available - wire `gate-shim` there when it is.
(Codex is already used here as the cross-vendor review pair - orthogonal, working.)

### Cursor
Reads rules files (`AGENTS.md` / project rules). With no dependable pre-tool hook the
gate is **advisory only**: the agent reads the doctrine but nothing blocks a
violating action. Tier 1 still ports.

### Generic / CI-less local hook
No agent runtime needed - run the gate in a git `pre-commit`/`pre-push` or a Make
target by feeding it the diff/command. The drift checks already run this way in
`scripts/measure/preflight-premerge.sh`.

## Limits
- **Advisory ≠ enforced.** Without a pre-tool hook, `gate-shim` can't be *reached*
  before a call runs - the agent is told the rule, nothing blocks it.
- **Hook API names evolve.** The shims are stable; the per-runtime glue must be
  verified against each runtime's current extension docs.
- **These shims are seams, not plugins.** `tests/portability_check.sh` pins them; the
  per-runtime glue that calls them ships separately at
  `governance/templates/adapters/` (opencode - verified live; Hermes - written, not yet
  run against a live install). Everything else is the sketches above.
