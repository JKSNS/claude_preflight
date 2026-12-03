# templates/personas/

Eight tone presets that change how an agent writes, plus `../SOUL.md.template` which selects
one.

## This is preference, not machinery

Nothing in the policy gate, the session bundle, or any test reads these files. They alter
phrasing and nothing else. If you delete this directory and `SOUL.md.template`, the agent falls
back to its default voice and every other part of the bundle behaves identically.

They exist because a consistent voice makes long sessions easier to read, and because a terse
persona measurably shortens output. That is a personal workflow preference. Treat this folder
as an example of the pattern rather than something to adopt.

## The presets

| File | Voice |
|---|---|
| `technical.md` | Dense, precise, assumes domain knowledge |
| `concise.md` | Short sentences, minimal preamble |
| `caveman.md` | Extreme brevity, caps sentence length aggressively |
| `debugger.md` | Hypothesis-first, states what it would check next |
| `switzerland.md` | Neutral, presents options without advocating |
| `low-cortisol.md` | Calm register, avoids urgency language |
| `high-cortisol.md` | Urgent register, foregrounds risk |
| `silly.md` | Informal. Included for completeness; not recommended for real work |

## How it is wired

`scripts/extras/soul.sh set <persona>` copies a preset into the project as `SOUL.md`. The session
bundle includes `SOUL.md` when it exists. No `SOUL.md` means no persona, which is the default
state after install.

## Do you need this?

No. It is the most removable directory in the repository. Delete both this folder and
`SOUL.md.template` if you want the agent's default voice, or keep one preset and drop the other
seven.
