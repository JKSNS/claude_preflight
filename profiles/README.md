# profiles/

One JSON file that records which model handles which job, and the environment
variables that put that routing into effect.

## Why it exists

The bundle uses more than one model on purpose. Reasoning and governance work
goes to Claude; graphify's semantic extraction goes to a local Ollama model
because that step is high-volume, structured, and expensive to buy from an API
(see `GRAPHIFY.md`). Without a single recorded source for that split, the model
IDs end up hardcoded across `graphify-sync.sh`, `ollama-restart.sh`, hooks, and
`~/.claude/settings.json`, and they drift. `profiles/default.json` is the one
place the split is written down, and `scripts/graph/model-profile.sh` is the only
thing that reads it.

The folder is plural for historical reasons. There used to be an offline
profile and an online profile; that toggle was removed in 0.7.0 and only
`default.json` remains. Nothing scans the directory for other files, so adding
`profiles/mine.json` does nothing on its own.

## Schema

| Key | Type | Effect |
|---|---|---|
| `_comment` | string | Note to humans. Ignored. |
| `profile_name` | string | Label. Not read by any script. |
| `env` | object | The load-bearing part. `model-profile.sh apply` merges every key into the `env` block of `~/.claude/settings.json`. |
| `models` | object | `primary` / `fast` / `extraction`, each `{provider, model, description}`. Display only - `model-profile.sh show` prints it. Editing it changes nothing at runtime. |
| `required_models` | array | Ollama tags that `model-profile.sh check` verifies are pulled. |

Only `env` and `required_models` change behavior. `models` is documentation
that happens to live in JSON.

The env vars that do something:

| Variable | Read by | Effect |
|---|---|---|
| `OLLAMA_HOST` | `graphify-sync.sh`, `preflight.sh`, `ollama-restart.sh`, graphify skill | Ollama endpoint. Default `http://host.docker.internal:11434` is a container-to-host address; on bare metal you want `http://localhost:11434`. |
| `GRAPHIFY_MODEL` | `graphify-sync.sh`, `ollama-restart.sh` | Ollama tag used for extraction. |
| `PREFLIGHT_EXTRACTION_MODEL` | `skills/graphify/SKILL.md` | `ollama:<tag>` routes extraction to local Ollama. Unset it and graphify falls back to Claude subagents, which works but costs tokens. |
| `PREFLIGHT_PRIMARY_MODEL` | nothing in this repo | Declarative record only. Claude Code reads `ANTHROPIC_MODEL`, not this. |
| `PREFLIGHT_FAST_MODEL` | nothing in this repo | Same - a note, not a control. |

## Commands

```
./scripts/graph/model-profile.sh show     # print the routing table
./scripts/graph/model-profile.sh apply    # merge env into ~/.claude/settings.json
./scripts/graph/model-profile.sh check    # confirm Ollama has required_models pulled
```

`apply` writes to your global `~/.claude/settings.json`, not to the project.
That is a machine-wide side effect. Read the file first if that matters to you.

## Do you need this?

Probably not, unless you run graphify against local Ollama. Every script that
reads these variables already has the same value hardcoded as its shell default,
so an unset environment behaves identically to an applied profile.

Delete the folder and: `model-profile.sh` exits 2 with "cannot locate
profiles/default.json", and `governance-check.sh` downgrades its "Model routing"
section to a warning. Nothing else notices. The policy gate, Cedar evaluation,
hooks, the ratify queue, and graphify itself all keep working.

## Caveats

- **Pinned model IDs go stale.** `claude-opus-4-7` and
  `claude-haiku-4-5-20251001` are what the author was using; they are not
  validated at runtime and no test asserts them.
- **`install.sh` does not copy this folder.** It installs
  `scripts/graph/model-profile.sh` into a target project but leaves `profiles/`
  behind, so in an installed project the script fails to locate the profile
  unless you set `PREFLIGHT_HOME` or keep the bundle at
  `~/.claude/preflight-bundle/`. Known gap, not a design choice.
- **The Ollama routing is a personal preference, not a requirement.** It exists
  to keep extraction cost at zero. To invert it: delete the
  `PREFLIGHT_EXTRACTION_MODEL` line from `env` and empty `required_models`, and
  graphify extracts with Claude subagents instead. To keep local extraction but
  use a different model, change `GRAPHIFY_MODEL`,
  `PREFLIGHT_EXTRACTION_MODEL`, and `required_models` together - they are three
  copies of the same fact and nothing keeps them in sync.
- **No validation.** There is no schema check and no test covering this file. A
  typo surfaces as a `KeyError` from `model-profile.sh`, not a clear error.
