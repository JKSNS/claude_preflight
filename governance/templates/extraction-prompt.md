# Extraction prompt - "what made this project work?"

Copy-paste this prompt into ANY agent (Claude Code, Codex, Cursor, ChatGPT, Hermes, etc.) running in a project you've had success with. The agent will scan the project and return a structured report of patterns worth importing into `claude_preflight` (or any other agent setup).

**Then**: feed the report into `claude_preflight` via `./scripts/governance/upstream-entry-from-intake.sh` or the `/codex-intake` G0-G5 pipeline.

---

## The prompt (copy from below)

```
You are conducting a pattern-extraction audit on this project. The user has had unusual success here - your job is to figure out what about the project's governance, harness, prompts, or working agreements made that possible, so the patterns can be ported to another project.

Scan the project for the following artifact classes and produce a structured report. For each artifact, extract the verbatim text where it's tight, summarize where it's verbose, and tag with a confidence level (high / medium / low) for whether this pattern is worth porting.

## Classes to scan

1. **Governance documents** - anything that constrains behavior. Look for: CONSTITUTION.md, AGENTS.md, ANTI_PATTERNS.md, GOVERNANCE.md, INTERACTION_STANDARDS.md, README rules sections, PRINCIPLES.md, PROTOCOLS.md, ADRs, docs/*.md with strong directives (MUST / NEVER / P0 / golden rule / mandate / forbidden / always / never).

2. **Harness configuration** - what shapes how the agent operates. Look for: `.cursorrules`, `CLAUDE.md`, `AGENTS.md`, `~/.codex/AGENTS.md`, `.aider.conf.yml`, devcontainer / Dockerfile, hooks (`.git/hooks/`, `~/.claude/hooks/`, `~/.hermes/hooks/`), policy files (`governance/policy/cedar/*.cedar`, `*.cedar`), MCP server configs, slash skills (`skills/*/SKILL.md`), system prompts.

3. **Prompts that recur** - boilerplate / framing / role-statements you find COPIED across multiple files. These are the project's "muscle memory" - extract verbatim. Especially: prompts at the top of skill files, system messages, agent dispatch templates.

4. **Phrases that recur in conversation** - search SESSION_LOG / conversation history / commit messages / PR descriptions for phrases the user OR agent repeats. Each recurrence is a signal that the phrase is doing load-bearing work. Examples: "from now on", "every time", "no exceptions", "ship it", specific trigger words for slash commands, specific feedback phrases.

5. **Anti-patterns + incident write-ups** - searches for "we got burned", "incident", "post-mortem", "regression", "fixed in commit", failure logs, captures of what went wrong. These often encode the SHARPEST rules.

6. **Working agreements** - explicit + implicit. The contract between user and agent. Look for: "I prefer", "always do X", commit message style, PR review checklists, "no commits unless asked", reviewer ≠ author rules, dual-vendor review requirements.

7. **Methodology artifacts** - written processes. Wave / sprint / milestone definitions, retrospective templates, decision frameworks (e.g. council patterns, debate, devil's-advocate), test discipline (TDD / golden tests / regression-first), pair-programming defaults.

8. **Memory / state mechanisms** - what survives sessions. Look for: memory directories (`memory/`, `~/.claude/projects/*/memory/`), context packs, project ingests, snapshot mechanisms, session logs, completion logs (COMPLETED.md), milestone files (MILESTONES.md / TODO.md).

9. **Observability + calibration** - what gets measured. Look for: outcome ledgers, failure ledgers, success metrics, dashboards, drift detectors, audit logs, parity tests.

10. **The "muscle"** - things the user does that aren't documented but are visibly working. Examples: a specific way they phrase clarifying questions, a habit of pairing with codex on every architectural decision, always running tests before committing. Surface these as "implicit patterns."

## Output format

Produce a single markdown file with these sections:

### Summary (≤200 words)
What made this project work, distilled. Be specific.

### Top 10 patterns to port (ranked by leverage)
For each: 
- **Name** (short)
- **Class** (one of the 10 above)
- **Verbatim source** (file path + line range, OR exact quote)
- **Why it works here** (1-2 sentences)
- **How to port to claude_preflight** (1-2 sentences - concrete: which file to add it to, which hook to wire it into)
- **Confidence** (high / medium / low)

### Anti-patterns explicitly avoided (5-10 items)
Things this project deliberately does NOT do. As valuable as patterns adopted.

### Phrases worth stealing (verbatim list)
Phrases that earn their tokens - trigger words, refusal templates, framing devices.

### Open questions for the user
3-5 questions whose answers would change which patterns are highest-leverage to port. Don't ask anything you could answer by reading more files.

### What I could NOT figure out
Say what you know. If a pattern is clearly load-bearing but you can't tell why, say so.

## Rules

- **Verbatim where tight, summarize where verbose.** Don't paraphrase a 3-line rule into 10 lines. Don't quote a 200-line doc verbatim.
- **Cite every claim** with file:line or "user said in <conversation marker>".
- **Tag confidence accurately.** If you're guessing why a pattern works, mark it low-confidence and say what evidence would raise it.
- **Don't flatter the project.** If something looks like complexity-for-its-own-sake, say so under "Anti-patterns explicitly avoided" with reasoning.
- **No invented patterns.** If you didn't find it in the artifacts, don't list it.

## Length budget

2000-4000 words. Tighter is better. If your report is over 4000 words you're summarizing too much OR including patterns that aren't load-bearing.
```

---

## How to use the report

1. Save the agent's output to `governance/intake/<source-project-name>-<date>.md`
2. Walk the "Top 10 patterns to port" through `./scripts/governance/upstream-entry-from-intake.sh` (or the `/codex-intake` G0-G5 pipeline)
3. For each adopted pattern, log to `governance/idea_log.md` with `Source: <project>` so attribution survives.
4. Run the next refresh (`./scripts/lifecycle/preflight.sh --refresh`) to surface any patterns that need cross-checking against your existing doctrine.

## Why this is in a template

This prompt is portable - any agent on any project can run it. The OUTPUT is what's specific to the project. The prompt itself stays generic so you can reuse it on every project you've worked in, accumulating patterns into `claude_preflight` over time.

If you find improvements to the prompt itself, edit `governance/templates/extraction-prompt.md` and submit it as an amendment per the Tier A / B / C ladder in `governance/CONSTITUTION.md`.
