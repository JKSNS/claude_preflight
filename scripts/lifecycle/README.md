# scripts/lifecycle/

Installing, adopting, upgrading, checking and removing claude_preflight in a project.

| File | What it does |
|---|---|
| `preflight-adopt.sh` | Brings the bundle into an existing project without overwriting its agent rules or hooks. |
| `preflight-doctor.sh` | Health report: gate LIVE, DEGRADED or OFF, installed-file drift, ratify queue. |
| `preflight-upgrade.sh` | Re-syncs the installed skills and hooks in `~/.claude`, with a backup first. |
| `preflight-rollback.sh` | Restores a backup or unwires the gate without deleting doctrine. |
| `preflight-feature.sh` | Installs, removes or reports on optional features. |
| `preflight-devcontainer-init.sh` | Scaffolds a `.devcontainer/` into a target project. |
| `preflight-migrate-cedar.sh` | Moves a project still on the legacy policy engine over to Cedar. |
| `preflight.sh` | The older environment validator. Prefer `preflight-doctor.sh`. |
| `repair-hooks.sh` | Cleans orphan hook entries out of `~/.claude/settings.json`. |
| `fresh.sh` | Purges this project's preflight state and reinstalls, after a snapshot. |
| `self-update.sh` | Pulls the latest claude_preflight and reinstalls. |
| `uninstall.sh` | Removes the integration from the current project. |

All of these are run by hand. None run automatically.
