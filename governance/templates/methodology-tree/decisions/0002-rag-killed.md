---
status: Accepted
date: 2026-05-15
deciders: project owner + Claude (Opus 4.7) + RAG vs graphify LLM Council (5 lenses + 5 reviewers + chairman synthesis)
---

# ADR 0002: RAG layer killed permanently for claude_preflight

## Status

**Accepted** (2026-05-15). Reversal requires: (1) corpus growth past 500 chunks at 500-token granularity AND (2) hand-labeled eval showing graphify misses >30% of doc-class queries.

## Context

The wave-1 RAG-vs-graphify research agent recommended a hybrid architecture: keep graphify as the spine, add a narrow retrieval layer over docs/comments/ADRs only (NOT code bodies) via local embeddings + vector store, reusing the existing sync cron. The user fired an LLM Council to validate before committing.

The council (5 lenses + 5 anonymized reviewers + chairman synthesis at `governance/councils/20260515T161915Z/stage3-synthesis.md`) **rejected all four framed options (a/b/c/d)** and recommended a 4-hour corpus-count probe before any infrastructure investment.

Probe result, 2026-05-15:

```
total .md files: 135
total words across all .md: 168,671
estimated chunks at ~500 tokens / ~375 words each: 449
kill criterion (per council): chunks < 500 -> retrieval layer KILLED PERMANENTLY
verdict: 449 < 500 -> KILLED
```

## Decision

**Do not build a separate retrieval layer for claude_preflight.** Stay graphify-only. The corpus is too small for local embeddings to differentiate from BM25 or naive grep. A hybrid would import permanent dual-index maintenance tax against zero measurable recall gain.

## Alternatives considered

- **(a) Keep graphify-only as-is.** Effectively what we are doing. Adopted as the default, gated by the kill criterion above.
- **(b) Replace graphify with retrieval-only.** Loses on every dimension the wave-1 research surfaced (definition lookup, dep impact, freshness, session-priming fit). Rejected.
- **(c) Hybrid (KG + retrieval over docs/comments/ADRs).** Wave-1 recommendation. Rejected by council on five grounds: docs/code-body boundary unenforceable, embeddings break negation in directive text, no concrete graphify-misses produced, embeddings vs BM25 indistinguishable on this corpus volume, reversibility asymmetry.
- **(d) Hybrid + 1-week query log first.** Half-measure: still presupposes the build. Rejected.
- **(e) [implied] Run a corpus probe before deciding.** Adopted from chairman synthesis as the gating action; result is this ADR.

## Consequences

**Positive:**
- Zero new infrastructure (no second model pull, no vector-store extension, no second sync daemon, no router).
- Maintenance surface stays single-engine.
- Reversibility preserved: the kill criterion is a measured threshold, not a permanent lock.

**Negative:**
- If a use case later emerges that genuinely needs semantic-intent search (unmeasured today), we will face the rebuild cost from zero.
- The council ran in single-model mode. Convergence reflects rhetoric selection within one model, not multi-model truth-seeking. A Codex or Ollama lens might have weighted the GraphRAG accuracy delta on multi-hop queries differently. Confidence: medium-high on the kill, low on "no better retrieval architecture exists."

## References

- Council session: `governance/councils/20260515T161915Z/`
- Chairman synthesis: `governance/councils/20260515T161915Z/stage3-synthesis.md` (LOG TO: idea_log)
- Idea log entry: `governance/idea_log.md` (2026-05-15 council: rejected, stay graphify-only)
- Wave-1 research: original hybrid recommendation that the council overrode

## Renewal trigger

Re-evaluate if either: (1) corpus grows past 500 chunks (run `find ... -name '*.md' | xargs wc -w` and divide by 375), OR (2) the user produces three concrete graphify-miss incidents from real session work (per Reviewer 4's stage-2 ask), OR (3) the project's mission target shifts in a way that makes semantic-intent search load-bearing for it.
