# Coherence benchmark - measured results (2026-07-30)

The project has claimed since inception that the SESSION_START bundle keeps an agent
coherent across compaction ("every compaction must yield a SHARPER post-compact agent").
That claim had no number. `tests/coherence_benchmark.py` attaches one, and the answer is
more interesting - and less flattering - than the claim.

## Method

Questions about the design spine, scored by deterministic keyword matching with
`forbidden` distractors that zero a question when a plausible wrong answer appears. No
model grades another model. Three arms, three repetitions each, headless `claude -p`:

| Arm | Condition | Represents |
|---|---|---|
| A | empty dir, no bundle, no files | the floor: a post-compact agent with nothing re-injected |
| B | **full repo** on disk, bundle generation disarmed | a realistic post-compact agent that must rediscover |
| C | bundle prepended, no file access | the anti-forgetting mechanism doing its job |

Arm B exists because comparing C against A alone would be a strawman. The real question
is whether re-injection beats rediscovery, since a briefed agent beating a blank one proves little.

Arm B's copy has `compile-session-start.sh` and `session-start-prime.sh` made
non-executable, because the SessionStart hook auto-runs the former and would otherwise
hand arm B the bundle for free. The run asserts this guard held.

## v1 was too blunt to answer the question

The first version asked questions answerable from a single grep ("what is the token cap").
Both B and C saturated at 100% and the headline was a meaningless tie:

| Arm | Accuracy | Avg |
|---|---|---|
| A amnesia | 29.2% | 57s |
| B rediscovery (docs only) | 100.0% | 57s |
| C injected | 100.0% | 38s |

No headroom, no discrimination. v2 raised difficulty (synthesis across ADRs, exact figures
with near-miss distractors, negative questions), gave arm B the **whole repo**, and made
**cost a first-class metric** - because accuracy alone always favours unbounded
rediscovery, and the bundle's actual claim is sharpness, which is accuracy per unit of
context spent.

## v2 result

| Arm | Condition | Accuracy | Turns | Context tokens | USD | Secs |
|---|---|---|---|---|---|---|
| A | amnesia | **18.9%** | 3.7 | 93,917 | 0.195 | 45 |
| B | rediscovery (full repo) | **100.0%** | 17.7 | 395,450 | 0.716 | 101 |
| C | injected (bundle) | **70.0%** | 5.3 | 158,751 | 0.461 | 69 |

**Headline: injection scores 30 points WORSE than rediscovery, using 2.5x less context and
3.3x fewer turns.**

Per question, the pattern is unambiguous:

| Question | A | B | C |
|---|---|---|---|
| engine_evidence | 0% | 100% | 67% |
| fail_opens | 22% | 100% | 33% |
| mutation_self_approve | 50% | 100% | 100% |
| approval_authority | 0% | 100% | 100% |
| bundle_numbers | 0% | 100% | 100% |
| passwd_exclusion | 0% | 100% | 100% |
| adopt_refusal | 0% | 100% | 50% |
| secret_var_source | 0% | 100% | **0%** |
| skipped_test | 100% | 100% | 100% |
| ci_stance | 17% | 100% | 50% |

## What this shows

**The bundle is a fast index, not a replacement for the corpus.** Arm C scored 100% on
every fact the bundle carries and failed precisely where the bundle is silent. Grepping the
generated bundle confirms it directly - none of `secret_var_names`,
`PREFLIGHT_GATE_DISABLE`, `0004`, `auto-wire`, or `world-readable` appear in it. The 30
point deficit is not the model failing to use the bundle; it is the bundle not containing
the answers.

**So "compaction yields a sharper agent" is true on cost and false on depth.** Against a
blank agent the bundle is worth +51 points. Against an agent that still has the
filesystem it is worth **-30 points and a 60% context saving**. Both halves of that
sentence are the finding. Quoting either alone would misrepresent it.

**The right claim to make publicly** is therefore narrower than the one the project has
been making: the bundle restores most of the spine at a fraction of the retrieval cost, and
an agent needing depth must still read the docs. It is a cache, not a memory.

## The unexpectedly useful part: this is a bundle gap detector

Because arm C fails exactly where the bundle is silent, the per-question column is a
**list of load-bearing facts missing from the bundle**. That is a closed improvement loop
the project did not previously have:

1. Run the benchmark.
2. Every arm-C miss is a candidate omission in `compile-session-start.sh`.
3. Add the genuinely load-bearing ones.
4. Re-measure **on fresh questions**.

Step 4 is not optional. Re-running these same ten questions after tuning the bundle to
them measures overfitting, not coherence. No bundle change has been made on the strength
of this run for exactly that reason - doing so and then reporting the improved number
would be the metric-gaming this project exists to refuse.

## Bearing on the score

Coherence/anti-forgetting does **not** reach 10/10, and this run moves it less than the
first one appeared to. What exists now is a discriminating instrument and a clear
negative result - which is the prerequisite for improvement, not the improvement itself.

Path to 10/10:
1. Close the measured bundle gaps in `compile-session-start.sh`.
2. Build a held-out question set and validate there, never on the tuning set.
3. Add a turn budget so accuracy is measured under the context pressure a real
   post-compact agent faces, rather than with unlimited rediscovery.
4. Re-run and publish whatever comes back.

Not wired into `self-test.sh`: each run spends real tokens on nested sessions
(~$1.40/run at 3x3). It stays an on-demand tool - `python3 tests/coherence_benchmark.py`.
