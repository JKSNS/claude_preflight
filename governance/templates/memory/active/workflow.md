# Workflow memory (active)

Loaded into agent context at session start. Codifies the review, dependency, git, and architectural rules from `governance/AGENTS.md` and `governance/PROJECT_MEMORY_CONTRACT.md` whose violation is hard-blocked or approval-gated.

## Hard-blocked (deny)

- Force push to a protected branch (`governance/policy/cedar/git.cedar`)
- Skipping git hooks (`--no-verify`, `--no-gpg-sign`, `-c commit.gpgsign=false`) on commits to a protected branch (`governance/policy/cedar/git.cedar`)
- Writes to a `.git/` internal path (`governance/policy/cedar/filesystem.cedar`)

## Approval-gated (require_approval)

- Dependency changes (add / remove / upgrade) - must be pinned (`governance/policy/cedar/dependencies.cedar`)
- Force push to a feature branch (`governance/policy/cedar/git.cedar`)
- `git reset --hard`, rebase of a protected branch (`governance/policy/cedar/git.cedar`)
- Writes to high-impact files - lockfiles, CI workflows, Dockerfiles, `policy/`, `governance/`, `methodology/CONSTITUTION.md`, `governance/CONSTITUTION.md`, `governance/AGENTS.md`, any `governance/policy/cedar/*.cedar`, `~/.claude/settings.json` (`governance/policy/cedar/filesystem.cedar`)
- Self-review on non-doc changes - author agent must not equal reviewer agent (`governance/policy/cedar/review.cedar`)

## The Continuation Contract

Before reporting any non-trivial work as done, emit the verbatim 6-field block: `Goal: / Evidence gathered: / Next warranted action: / Did I take it? If not, why not? / Stop condition met: / Residual risks / handoff:`. Trivial-task fast path collapses to `Contract: trivial - <action> done.` (single tool call, no policy gate fires, no doctrine touched, no external state changed). See `methodology/PROTOCOLS.md`.

## Vendor-in commits

Every commit that adds files under `vendor/`, `third_party/`, `upstream/`, `vendored/` requires a matching entry in `UPSTREAM.md` answering the 5-Q METHODOLOGY schema (story / sequence / triggers / adopt-improve-contribute / methodology delta). See `methodology/PROTOCOLS.md` "Vendor-in commit" entry.

## Cross-references

- `governance/policy-map.md` - full rule-to-policy mapping
- `methodology/PROTOCOLS.md` - Before drafting doctrine / Before merging to main / After incident / The Continuation Contract / Vendor-in commit
- `skills/codex/SKILL.md` - `/codex:rescue` for mandatory pair-programming on non-trivial diffs
- `skills/codex-intake/SKILL.md` - `/codex:intake` for the G0 - G5 capability intake pipeline
- `skills/council-maintenance/SKILL.md` - lightweight subset-council (3 lenses, 4 calls) for ongoing project maintenance
