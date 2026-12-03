# Council stage 2: Anonymized peer review

You are reviewing the outputs of a {{N}}-member council that has just produced independent responses to a decision. {{N}} anonymized responses are below, labeled {{LETTERS}}. You do not know which lens produced which response. Evaluate them on merit.

**Grounding requirement (mandatory):** verify every load-bearing claim against the actual repo before endorsing it - open the file, cite `path:line`. The highest-value reviews fact-check the responses against disk; an unchecked claim is filler.

The original question is at the top. Read each response. Then answer three questions.

---

## Question

{{QUESTION}}

## Responses

{{RESPONSES}}

---

## Your three questions

1. **Strongest response, with reasoning.** Pick exactly one of: {{LETTERS}}. State why it's strongest. "Strongest" means: most likely to lead the user to the right action, given everything in front of you. Not "longest" or "most polished."

2. **Biggest blind spot, with reasoning.** Pick the response with the most consequential thing missing. State what's missing and why it matters. (You may also note blind spots in other responses, but lead with the worst.)

3. **What did ALL {{N}} miss?** This is the most important question. Reading all {{N}} together, what didn't anyone raise that the user genuinely needs to consider before deciding? This is where the meta-value lives - what the cognitive uniformity of the group hid.

Output format. Three sections, lettered. Direct prose; no preamble.

```
A. Strongest response: <letter>
   <reasoning, ≤100 words>

B. Biggest blind spot: <letter>
   <what's missing and why it matters, ≤100 words>

C. What ALL five missed:
   <one to three things, ≤200 words. This is the highest-value section. Don't pad. If you genuinely think they covered everything, say so - but say whether you've actually pressure-tested that claim.>
```

Refuse to flatter. Refuse to be polite. The user is making a real decision; they need a straight read of the group's work.


---

## Required output trailer

Your response MUST end with three trailer lines on their own rows (no markdown, no quotes):

```
STRONGEST: <one of {{LETTERS}}>
BLIND_SPOT: <one of {{LETTERS}}>
MISSED: <one sentence under 120 chars>
```

The Reporter-tool gate refuses to advance to chairman synthesis without these three lines.
