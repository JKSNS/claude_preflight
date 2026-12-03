# skills/graphify/

The `/graphify` skill turns a folder of files into a knowledge graph with
community detection, then lets you query it by traversal instead of by grep.

## Why this exists

An agent that greps its way around a codebase re-derives the same structure every
session and still misses cross-file relationships. Graphify writes the structure
down: `graphify-out/graph.json` persists across sessions, every edge is tagged
EXTRACTED, INFERRED, or AMBIGUOUS so invented links stay visible as such, and
community detection surfaces connections nobody would think to ask about. It
handles code, docs, papers, images, and audio or video via transcription.

Invoke it to build or refresh the graph, and use `query`, `path`, and `explain` for
cross-module questions where grep would scan blindly.

## Files

| File | Contents |
|---|---|
| `SKILL.md` | The full reference, and a long one: the ordered build pipeline, incremental update, clustering, the query and path and explain subcommands, exports (HTML, SVG, GraphML, Neo4j, Obsidian, wiki, MCP), and the rules for tagging edges. |
| `LICENSE`, `LICENSE-MIT`, `NOTICE` | graphify's licence texts and notice, copied unchanged from the `graphifyy` 0.9.121 package. They cover `SKILL.md`. |

The implementation is the `graphifyy` pip package; step 1 of the skill installs it
if missing. Nothing here executes on its own. This `SKILL.md` is a modified copy of
the one that package ships, written by Safi Shamsi and the Graphify contributors
(https://github.com/Graphify-Labs/graphify, Apache-2.0, earlier portions MIT). It's
kept because the packaged version lags on Ollama routing, so it can drift from the
installed package.

## Do you need this

Optional, but it's one of two skills `install.sh` copies into `~/.claude/skills/`,
and this project's `CLAUDE.md` tells the agent to consult `graphify-out/` before
answering architecture questions.

Deleting the folder leaves the rest of the bundle working - the governance layer
doesn't depend on the graph, and the install step is guarded so it skips without
failing. Drop the graphify guidance from `CLAUDE.md` at the same time, so the agent
isn't pointed at a graph that will never be built.
