# audits/playbooks/council/

Seven review personas used by `scripts/governance/council.sh` to look at one decision from several
independent angles.

## Why it exists

A single reviewer, human or model, tends to find one class of problem and stop. Running the same
proposal past deliberately different lenses surfaces objections that a single pass misses: the
skeptic attacks the premise, the engineer attacks the implementation, the architect attacks the
fit with everything else.

Each file is a prompt describing one viewpoint. They are not code and nothing executes them
directly; `council.sh` reads them when convening a review.

## The roster

| Persona | Angle it takes |
|---|---|
| `architect.md` | Does this fit the existing design, and what does it foreclose |
| `engineer.md` | Is the implementation sound and maintainable |
| `skeptic.md` | Is the premise wrong, and what evidence is missing |
| `fresh-eyes.md` | What would confuse someone seeing this for the first time |
| `maximalist.md` | What would the ambitious version look like |
| `peer-review.md` | Would this survive external review |
| `chairman.md` | Synthesises the others into a decision |

## The roster is a preference

Seven lenses is a judgment about diminishing returns, not a finding. Add one, drop three, or
rewrite them all. `council.sh` reads whatever files are present, so changing the roster is a
matter of editing this directory. A council of two is still better than a council of one.

## Do you need this?

No. It is a review practice, not machinery. Nothing in the policy gate, the tests or the session
bundle depends on it. Delete the directory and `council.sh` has no lenses to convene.
