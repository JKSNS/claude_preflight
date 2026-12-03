---
name: council-maintenance
description: Lightweight subset-council for ongoing project maintenance - 3 lenses, 1 reviewer, 1 chairman (4 calls vs the full 11-call council). Used for weekly review, post-mutation second-order checks, and integration drift assessment. Distinct from /council-decide which is reserved for high-stakes multi-option decisions.
trigger: /council-maintenance
---

# /council-maintenance

A lighter, recurring council pass for project upkeep. Where the full 11-call council (`scripts/governance/council.sh decide`) is reserved for high-stakes multi-option decisions and project brainstorming, this skill runs a 4-call subset on a maintenance question and writes the result as a retrospective. Use it for weekly review, second-order audits after constitutional mutations, and drift assessment after a run of integrations.

Aliases: `/council:maintain` and `/maintain` both resolve here.

## How it differs from the full council

| | Full council (`/council-decide`) | Maintenance council (this skill) |
|---|---|---|
| Lenses | 5 (contrarian, first-principles, expansionist, outsider, executor) | 3 (contrarian, executor, first-principles) |
| Reviewers | 5 anonymized peer reviewers | 0 - chairman synthesizes lens responses directly |
| Chairman | 1 synthesis | 1 synthesis |
| Total model calls | 11 | 4 |
| Output | `governance/councils/<TS>/` (full session tree) | `methodology/retrospectives/<TS>-maintenance-<slug>.md` (single file) |
| Cadence | Ad-hoc, high-stakes | Recurring, ambient |

The skipped lenses are deliberate: expansionist is overkill for upkeep (the project's scope is already set), and outsider is slow to spin up for a recurring pass. The collapsed reviewer stage trades some bias-detection for budget - the chairman still flags blind spots from the three raw lens responses.

## Usage

```
/council-maintenance                                 # ad-hoc; prompts for question
/council-maintenance "<question>"                    # ad-hoc with explicit question
/council-maintenance --triggered cron                # scheduled weekly review
/council-maintenance --triggered p0-change           # auto-fired after constitution mutation
/council-maintenance --triggered integration-N       # auto-fired after N codex:intake integrations
/council:maintain                                    # alias
/maintain                                            # alias
```

## Trigger modes

### Ad-hoc - `/council-maintenance [question]`

If no question is supplied inline, prompt the user:

```
What maintenance question should the council deliberate?
(end with a blank line)
```

This is the manual entry point. The user names the question.

### Cron - `/council-maintenance --triggered cron`

Scheduled weekly (Sunday). Auto-question:

```
What in this project's last week of work warrants attention before next week starts?
```

Pulls context from:

- `WORKING_ON.md` (current task block, if present)
- `STATUS.md` (if present)
- `git log --since='7 days ago' --oneline` (recent commits)
- `methodology/retrospectives/` (most recent 3 retrospective files, head 60 lines each)

Cron registration is a separate follow-up task - this skill assumes the trigger is fired by an external scheduler that invokes Claude Code with the `--triggered cron` flag.

### P0 change - `/council-maintenance --triggered p0-change`

Fires automatically when `methodology/CONSTITUTION.md` or `governance/CONSTITUTION.md` is mutated. Auto-question:

```
Does this constitutional change have second-order effects on existing
protocols, principles, policies that we haven't updated yet?
```

The council gets this context.

- The diff of the constitutional file (`git show HEAD -- <file>`)
- `governance/policy-map.md` (full file)
- All `governance/principles/*.md` (head 40 lines each)
- All `methodology/protocols/*.md` (head 40 lines each)

Detection of the mutation is a separate follow-up task - this skill assumes the trigger is fired by a hook on the relevant file paths.

### Integration threshold - `/council-maintenance --triggered integration-N`

Fires when N or more `/codex:intake` runs have landed since the last maintenance review. Default N=5. Auto-question:

```
Have these integrations created drift in the methodology?
What needs re-architecting?
```

The council gets this context.

- The N most recent `audits/intake/<TS>/summary.md` files (full)
- `methodology/CONSTITUTION.md` (full)
- `methodology/retrospectives/` (most recent 3 retrospective files, head 60 lines each)

Counter detection is a separate follow-up task - this skill assumes the trigger is fired by a counter that compares `audits/intake/` entry count against the last entry recorded under `methodology/retrospectives/<TS>-maintenance-*.md`.

## Behavior

Mirrors `scripts/governance/council.sh decide --via agent`, condensed to three stages and four calls.

### Stage 0 - preflight refusals

Run before any model call:

1. **Validation-seeking.** Same regex as `scripts/governance/council.sh`:

   ```
   ^(am i right|validate|confirm) (that |my |this )
   ```

   Refuse with:

   ```
   This looks like validation-seeking, not maintenance review. The council
   finds blind spots; reframe as a neutral question and re-run.
   ```

2. **Combined budget.** Run `./scripts/governance/governance-check.sh` and parse for council usage. If full-council + maintenance-council combined have run more than 3 times in the last 7 days, refuse with:

   ```
   Combined council budget exceeded (>3 runs in 7 days across full and
   maintenance councils). If you're hitting this ceiling, you're using
   the council as procrastination. Wait or override with --force.
   ```

3. **Wrong tool.** If the question is a multi-option decision with stakes (heuristic: the question contains "should I X or Y", "decide between", "pick one of", or names two or more concrete alternatives), refuse and redirect:

   ```
   This is a high-stakes decision question, not a maintenance review.
   Use the full 11-call council instead:
       ./scripts/governance/council.sh decide "<question>"
       /council-decide "<question>"
   ```

### Stage 1 - three lenses in parallel

Resolve the playbook directory using the same lookup `scripts/governance/council.sh` uses (prefer `governance/templates/audits/playbooks/council/`). Spawn 3 subagents in parallel via the Agent tool. Each gets:

- The playbook for its lens (`contrarian.md`, `executor.md`, `first-principles.md`)
- The maintenance question
- Project context: head 200 lines of `.agent/context-pack.md` (preferred - already condensed). Fall back to `.agent/project-ingest.md` head, then `CLAUDE.md` head.
- For triggered modes: the trigger-specific context payload from the section above.

Each subagent returns 150 - 300 words. Save verbatim responses to a temporary working directory under `.agent/council-maintenance/<TS>/stage1-{lens}.md`.

### Stage 2 - chairman synthesis (no peer review)

Spawn 1 chairman subagent. The prompt template is the same `chairman.md` playbook, with placeholders:

- `{{QUESTION}}` - the maintenance question
- `{{RESPONSE_CONTRARIAN}}`, `{{RESPONSE_EXECUTOR}}`, `{{RESPONSE_FIRST_PRINCIPLES}}` - the three lens responses
- `{{PEER_REVIEWS}}` - set to `(none - maintenance council uses direct synthesis)` so the chairman knows the peer-review stage was skipped

Chairman output structure (same as full council):

```
## Where the council agrees
## Where the council clashes
## What all three may have missed
## Recommendation
## One thing to do first

LOG TO: <idea_log|task|amendment|nothing>
```

Save to `.agent/council-maintenance/<TS>/stage2-synthesis.md`.

### Stage 3 - write the retrospective

Slugify the question (lowercase, alphanumeric + dash, max 40 chars). Compose the final output at:

```
methodology/retrospectives/<YYYY-MM-DD>-maintenance-<slug>.md
```

Match the retrospective format defined in `governance/templates/methodology-tree/retrospectives/README.md`:

```
# maintenance-<slug>

## Origin
<trigger mode + the maintenance question>

## Decisions
<chairman's "Where the council agrees" + "Recommendation", as bullets>

## Mistakes
<chairman's "Where the council clashes" + "What all three may have missed", as bullets>

## Evolution
<one-line note on what changed in the project state since the last maintenance pass; pull from git log if cron mode>

## Lessons promoted
<the LOG TO routing, with a link to the idea_log entry or task ID if auto-routed>

---

## Audit trail

- Trigger: <mode>
- Stage 1 lenses: contrarian, executor, first-principles
- Full lens responses: `.agent/council-maintenance/<TS>/stage1-*.md`
- Chairman synthesis: `.agent/council-maintenance/<TS>/stage2-synthesis.md`
- One thing first: <chairman's one-thing-first line, verbatim>
```

### Stage 4 - auto-routing

Read the chairman's `LOG TO:` line:

- `idea_log` - capture via `./scripts/extras/idea-log.sh capture "<one-thing-first>" --title "maintenance: <slug>" --context "<retrospective path>" --synthesis "<recommendation>"`.
- `task` - create a new task via the TaskCreate tool with title `maintenance: <slug>` and body containing the recommendation plus a link to the retrospective.
- `amendment` - surface to the user with the recommendation and ask whether to open a PROMOTION_QUEUE candidate (do not auto-write amendments - those need human ratification).
- `nothing` - print the synthesis inline and exit.

## Outputs

Every run writes:

- `methodology/retrospectives/<YYYY-MM-DD>-maintenance-<slug>.md` - the user-facing retrospective.
- `.agent/council-maintenance/<TS>/stage1-{contrarian,executor,first-principles}.md` - raw lens responses.
- `.agent/council-maintenance/<TS>/stage2-synthesis.md` - raw chairman output.
- `.agent/council-maintenance/<TS>/meta.json` - `{timestamp, trigger, question, lenses, log_to}`.

Conditionally:

- `governance/idea_log.md` - appended row if `LOG TO: idea_log`.
- New task via TaskCreate if `LOG TO: task`.

## Refusals

- **Wrong tool.** Multi-option high-stakes decisions go to the full council. Send the user there and abort.
- **Validation-seeking.** Same regex floor as the full council. Print the refusal and abort.
- **Budget exceeded.** Combined council usage > 3 in 7 days. Show the budget message and abort. Override only via explicit `--force`.
- **Missing playbooks.** If `governance/templates/audits/playbooks/council/` is not findable, print the install hint:

  ```
  Council playbooks not found. Run `./scripts/lifecycle/preflight.sh govern` to
  install the governance layer, then retry.
  ```

- **Doc-only triggered run.** If `--triggered p0-change` fires but the diff touches no constitutional file, abort silently with `nothing to review`.

## Examples

### Ad-hoc

```
/council-maintenance "Are we accumulating governance docs faster than we're enforcing them?"
  -> stage 1: 3 lenses in parallel (contrarian, executor, first-principles)
  -> stage 2: chairman synthesis (no peer review)
  -> wrote methodology/retrospectives/2026-05-15-maintenance-governance-doc-drift.md
  -> LOG TO: amendment - surfaced for user review
  -> one thing first: audit policy-map.md for prose-only-acknowledged rows older than 30 days
```

### Cron-triggered (weekly)

```
/council-maintenance --triggered cron
  -> auto-question: What in this project's last week of work warrants attention?
  -> context: WORKING_ON.md + STATUS.md + 17 commits + 3 recent retrospectives
  -> stage 1: 3 lenses in parallel
  -> stage 2: chairman synthesis
  -> wrote methodology/retrospectives/2026-05-15-maintenance-weekly-review.md
  -> LOG TO: task - created task #248 "rotate adversarial-audit reviewer set"
  -> one thing first: rotate reviewer set; current set has run 9 audits unchanged
```

### P0-change-triggered

```
/council-maintenance --triggered p0-change
  -> mutation detected: governance/CONSTITUTION.md modified at 2026-05-15T08:12:33Z
  -> auto-question: second-order effects of this constitutional change?
  -> context: diff + policy-map.md + 6 principles + 9 protocols
  -> stage 1: 3 lenses in parallel
  -> stage 2: chairman synthesis
  -> wrote methodology/retrospectives/2026-05-15-maintenance-constitution-mutation-second-order.md
  -> LOG TO: amendment - surfaced 2 downstream protocols that need updating
```

### Integration-threshold-triggered

```
/council-maintenance --triggered integration-5
  -> 5 codex:intake runs landed since last review (threshold met)
  -> auto-question: drift in methodology from these integrations?
  -> context: 5 intake summaries + methodology/CONSTITUTION.md + 3 recent retrospectives
  -> stage 1: 3 lenses in parallel
  -> stage 2: chairman synthesis
  -> wrote methodology/retrospectives/2026-05-15-maintenance-integration-drift-assessment.md
  -> LOG TO: idea_log - captured under id=2026-05-15-1432
  -> one thing first: extract the recurring "external auth" pattern into its own protocol
```

### Refused - validation-seeking

```
/council-maintenance "validate that the new policy-map enforcement is sufficient"
  -> refused: this looks like validation-seeking, not maintenance review
  -> the council finds blind spots; reframe as a neutral question and re-run
  -> suggested reframe: "what gaps remain in policy-map enforcement after the recent change?"
```

## Authority model

This skill is additive to the full council, not a replacement. The full council remains the canonical instrument for high-stakes decisions; this skill is the recurring lighter pass for upkeep. The combined budget (3 runs / 7 days) covers both - they share rate.

The retrospective output is the durable artifact. The `.agent/council-maintenance/<TS>/` working directory is for audit trail only and may be garbage-collected after 30 days.
