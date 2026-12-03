---
name: codex
description: Pair-program with the Codex CLI as a mandatory second opinion - review HEAD diffs, run round-2 plan/review chains, route critical findings to the operator queue
trigger: /codex:rescue
---

# /codex:rescue

Treat Codex CLI (`codex-cli`) as a default reviewer, not an exception. Every non-doc change in this project should be seen by Codex at least once before it is called done. This skill wraps `scripts/governance/adversarial-audit.sh --reviewer codex_reviewer`, drives an interactive round-2 plan/review chain, and routes critical findings to a top-level `OPERATOR_QUEUE.md` so a human cannot miss them.

Aliases: `/codex` and `/codex review` both resolve here.

## Usage

```
/codex:rescue                       # review HEAD~1..HEAD with codex_reviewer
/codex:rescue --diff <range>        # review an explicit git range (e.g. main..HEAD)
/codex:rescue --plan                # interactive round-2 chain: plan -> review -> integrate -> re-review
/codex                              # alias for /codex:rescue
/codex review                       # alias for /codex:rescue
```

## Behavior

### Default mode - `/codex:rescue`

1. Resolve the range. If no `--diff` is supplied, use `HEAD~1..HEAD`.
2. Run the doc-only check (see Refusals). If the range only touches `*.md`, skip and print why.
3. Run:

   ```bash
   ./scripts/governance/adversarial-audit.sh --reviewer codex_reviewer <range>
   ```

4. Parse the resulting `audits/reports/<TS>.md` for the `## codex_reviewer` section.
5. Normalize each finding into the schema below and write `.agent/codex-rescue/<TS>/findings.json`.
6. Print the findings inline, ordered by severity descending. For each finding show: `severity  file:line  rationale  recommended_fix  promote_to`.
7. Auto-append a row to `OPERATOR_QUEUE.md` at the project root for every finding whose severity is `critical` or `high` (create the file with the header template if missing).
8. Print a one-line verdict: `GREEN` (zero findings of medium+), `YELLOW` (medium findings only), or `RED` (any critical/high). The skill MUST NOT mark anything done unless the latest run on the final state returned `GREEN`.

### Range mode - `/codex:rescue --diff <range>`

Same as default, but with the explicit range passed straight through to `adversarial-audit.sh`. Validate the ref before running - if `git rev-parse --verify` fails on the range or its base, abort with an error.

### Round-2 chain - `/codex:rescue --plan`

Interactive. The chain is mandatory not optional: do not allow a "looks fine, skip Codex" exit. The user can `abort`, but `abort` does not count as `done`.

1. **Read the plan.** Look for `WORKING_ON.md` in the project root. If present, read the active task block. If missing or empty, prompt the user inline:

   ```
   No WORKING_ON.md found. Paste the plan you want Codex to review,
   end with a blank line:
   ```

2. **Round 1 - Claude proposal.** Restate the plan as a structured proposal (goal, files touched, approach, risks, test surface) and write to:

   ```
   .agent/codex-rescue/<TS>/round1-claude-plan.md
   ```

3. **Round 1 - Codex review.** Pipe the plan to Codex via the same invocation the audit script uses:

   ```bash
   cat .agent/codex-rescue/<TS>/round1-claude-plan.md | codex review --quiet
   ```

   Capture stdout to `.agent/codex-rescue/<TS>/round1-codex-review.md`. Parse it for findings using the same normalizer as the default mode and append to `findings.json`.

4. **Surface and decide.** Print Codex's review inline. Then ask:

   ```
   Codex returned <verdict>. Choose: [i]ntegrate / [r]eplan / [a]bort
   ```

   - `integrate` - proceed to step 5.
   - `replan` - loop back to step 2 with the user's revisions.
   - `abort` - write `Status: aborted` into the run directory and stop. Do not mark the work done.

5. **Round 2 - Claude integration.** Apply Codex's recommendations to the plan (or to the actual code, depending on what the plan covered). Write the revised proposal to:

   ```
   .agent/codex-rescue/<TS>/round2-claude-revised.md
   ```

6. **Round 2 - Codex re-review.** Pipe the revised version through Codex again. Write `.agent/codex-rescue/<TS>/round2-codex-review.md`.

7. **Loop.** Repeat steps 4 - 6 (incrementing `roundN-*`) until Codex returns a `GREEN` verdict OR the user aborts. There is no fixed cap; the user controls termination.

8. **Final summary.** Print:

   ```
   Codex chain complete.
     Rounds: <N>
     Final verdict: GREEN | aborted
     Findings.json: .agent/codex-rescue/<TS>/findings.json
     Operator queue rows added: <M>
   ```

## Outputs

Every mode writes:

- `.agent/codex-rescue/<TS>/findings.json` - array of objects with fields:

  ```json
  {
    "severity": "low|medium|high|critical",
    "location": "path/to/file.py:42",
    "rationale": "why this is a finding",
    "recommended_fix": "what to change",
    "promote_to": "task|risk|test|policy|amendment|nothing"
  }
  ```

- `.agent/codex-rescue/<TS>/round*-{claude,codex}-*.md` - the raw round artifacts (chain mode only).
- `OPERATOR_QUEUE.md` (project root) - one row per critical/high finding. Header template when first created:

  ```
  # Operator queue - actions requiring human attention

  | TS | Severity | Location | Rationale | Recommended fix | Source |
  |----|----------|----------|-----------|-----------------|--------|
  ```

- `audits/reports/<TS>.md` - written by `adversarial-audit.sh` itself; not duplicated here.

## Refusals

- **No Codex CLI.** If `command -v codex` fails, print:

  ```
  codex CLI not found at $PATH. /codex:rescue is degraded.
  Fallback: rerun as `/govern audit` with --reviewer devil_advocate (headless ollama).
  Install codex: npm i -g codex-cli
  ```

  Do not silently fall through. The user must opt into the fallback explicitly.

- **Doc-only diff.** If `git diff --name-only <range>` returns only `*.md` paths, skip Codex per the doc-class rule in `governance/policy/cedar/review.cedar` and print:

  ```
  Diff is doc-only (N markdown files). Skipping Codex per governance/policy/cedar/review.cedar doc-class rule.
  Files: <list>
  ```

- **Empty diff.** If the range produces zero bytes of diff, abort with the same message `adversarial-audit.sh` uses (`nothing to audit`) and exit 0.

- **"Done" gate.** The skill MUST refuse to confirm completion of any task unless the most recent Codex run on the final state returned `GREEN`. If the user asks to mark something done after a `RED` or `YELLOW` verdict, surface the open findings and ask them to either fix-and-rerun or explicitly override with a one-line justification that gets logged into `findings.json` as `override_rationale`.

## Examples

```
/codex:rescue
  -> auditing HEAD~1..HEAD (1843 bytes of diff)
  -> codex_reviewer recorded
  -> findings: 2 (1 high, 1 medium)
  -> [HIGH]   src/router.py:88   missing null guard on cfg.fallback   add isinstance check before .get   promote_to=test
  -> [MEDIUM] src/router.py:104  log message leaks model id           redact before info()                promote_to=task
  -> wrote .agent/codex-rescue/20260514T143022Z/findings.json
  -> appended 1 row to OPERATOR_QUEUE.md
  -> verdict: RED (1 high)
```

```
/codex:rescue --diff main..HEAD
  -> auditing main..HEAD (12.4 KB of diff)
  -> codex_reviewer recorded
  -> findings: 0
  -> verdict: GREEN
```

```
/codex:rescue --plan
  -> reading WORKING_ON.md
  -> round 1 plan written: .agent/codex-rescue/.../round1-claude-plan.md
  -> codex review:
       - flag: plan does not specify rollback for the schema migration
       - flag: no test for the auth.middleware path you said you'd touch
  -> verdict: RED. Choose: [i]ntegrate / [r]eplan / [a]bort: i
  -> round 2 revised plan written
  -> codex re-review:
       - GREEN
  -> chain complete. Rounds: 2. Final verdict: GREEN.
```

```
/codex review
  -> alias -> /codex:rescue (default mode)
  -> auditing HEAD~1..HEAD (412 bytes of diff)
  -> diff is doc-only (1 markdown file). Skipping Codex per governance/policy/cedar/review.cedar doc-class rule.
  -> Files: docs/RISKS.md
```

```
/codex:rescue
  -> codex CLI not found at $PATH. /codex:rescue is degraded.
  -> Fallback: rerun as `/govern audit` with --reviewer devil_advocate (headless ollama).
  -> Install codex: npm i -g codex-cli
```
