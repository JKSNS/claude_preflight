# scripts/graph/

Helpers for the optional graphify knowledge graph and the local Ollama models it can use.

| File | What it does |
|---|---|
| `graphify-rebuild.sh` | Rebuilds the project's code graph. |
| `graphify-sync.sh` | Keeps the graph in sync, once or as a daemon. |
| `sync-health.sh` | Health check, and optional restart, for the sync daemon. |
| `soft-references.sh` | Writes overview nodes for large or excluded directories. |
| `model-profile.sh` | Shows, applies or verifies the model routing config. |
| `ollama-restart.sh` | Evicts the Ollama model after each inference call so it doesn't pin VRAM. |

Nothing here touches the gate. Delete the folder freely if you don't use the graph.
