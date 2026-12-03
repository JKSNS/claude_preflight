@AGENTS.md

The canonical agent rules-of-engagement live in `AGENTS.md` (imported above) - it
is the single source for behavior, shared across every agent tool. This file adds
only **Claude-specific** deltas.

## graphify (Claude-specific: knowledge-graph navigation)

The graphify knowledge graph lives in `graphify-out/`. It's generated and gitignored, so a fresh clone doesn't have it.

- If `graphify-out/` is missing, build it with `/graphify .` (setup in `GRAPHIFY.md`), or answer from `docs/ARCHITECTURE.md` and say the graph wasn't available.
- Once it exists, read `graphify-out/GRAPH_REPORT.md` for god nodes and community structure before answering architecture or codebase questions.
- If `graphify-out/wiki/index.md` exists, read it instead of the raw files.
- For cross-module "how does X relate to Y" questions, prefer `graphify query "<question>"`, `graphify path "<A>" "<B>"`, or `graphify explain "<concept>"` over grep - these traverse the graph's EXTRACTED + INFERRED edges instead of scanning files.
- After modifying code files in this session, run `graphify update .` to keep the graph current (AST-only, no API cost).
