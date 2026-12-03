# 0003 - graphify defaults to AST-only (no semantic extraction)

Status:    accepted
Date:      2026-05-25
Authors:   project
Reviewers: dual-vendor where required

## Context

graphify (the `graphifyy` pip package) can extract a semantic knowledge graph by calling a local Ollama model. An incident on 2026-05-17 pinned ~45GB of VRAM because inference calls omitted `keep_alive`, leaving the model resident. The fix added a keep_alive audit (`tests/ollama_keepalive_audit.py`), but the broader question remained: should semantic extraction run by default?

## Decision

Default graphify to **AST-only** extraction - zero API/Ollama cost, no VRAM risk, runs offline. Semantic extraction is opt-in (requires the `ollama` feature and an explicit model choice).

## Alternatives considered

- **Always-semantic** - rejected: re-introduces cost and the VRAM-pinning risk on every graph update; unacceptable as a default.
- **No knowledge graph** - rejected: loses the structural view used for architecture questions and orphan detection.

## Consequences

- **Positive** - safe, free, offline default; graph updates are cheap enough to run every session.
- **Negative** - AST-only extraction is blind to bash and markdown structure, so on a bash/markdown-heavy repo the graph models only a fraction of the system (23 of 224 files here). This is a known limitation, explicitly deferred; coherence checks were designed to be graph-*independent* because of it.
- **Reversibility** - cheap (enable the `ollama` feature to turn semantic extraction back on).

## References

- Related: `scripts/graphify-*.sh`, `tests/ollama_keepalive_audit.py`
