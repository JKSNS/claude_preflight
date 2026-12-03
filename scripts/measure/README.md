# scripts/measure/

Commands that measure or prove what the bundle does.

| File | What it does |
|---|---|
| `self-test.sh` | Runs every test suite and prints a pass and fail summary. |
| `preflight-prove.sh` | Fires representative tool calls through the live gate and checks each verdict and its latency. |
| `ab-replay.sh` | Replays dangerous and benign operations with and without the bundle, offline. |
| `ab-drive.sh`, `ab-live.sh` | Headless A/B runs against real agent sessions. These spend API credit. |
| `anti-forgetting-probe.sh` | Checks whether a project's design survives into a fresh session. |
| `preflight-benchmark.sh` | Measures gate latency on a project's policies. |
| `preflight-harden.sh` | Moves gate integrity to the OS (ADR 0010). Needs root to apply. |
| `preflight-premerge.sh` | The check to run before merging a feature branch. |

Delete the folder for day-to-day use if you like. You lose the ability to check the claims.
