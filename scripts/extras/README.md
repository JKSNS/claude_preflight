# scripts/extras/

Personal workflow tools. `install.sh` doesn't copy them, and nothing else depends on them.

| File | What it does |
|---|---|
| `idea-log.sh` | Captures idea-shaped statements verbatim into `governance/idea_log.md`. |
| `milestone.sh` | Creates and updates milestones in `MILESTONES.md`. |
| `outcome-ledger.sh` | Records predicted and actual outcomes per decision. |
| `confidence-gate.sh` | Gates an action on the agent's past calibration in that category. |
| `experiment.sh` | Runs a change as a measured experiment on its own branch. |
| `failure-replay.sh` | Keeps failures as a ledger the agent can check before repeating one. |
| `capability-radar.sh` | Looks for capability gaps in prompt history. |
| `continuum.sh` | State machine behind the `/continuum` command. |
| `soul.sh` | Manages `SOUL.md`, the per-project agent persona. |
| `wave.sh` | Runs build waves in order. |
| `ab-validate.sh` | Guided manual A/B. Superseded by `measure/ab-drive.sh` and `measure/ab-live.sh`. |

Delete any of them and nothing else changes.
