# templates/

Two small starter files that `install.sh` copies into an adopting project (or into
your home directory), meant to be edited afterwards rather than treated as fixed.

## Why this exists

Most of preflight is machinery that runs in place: hooks, scripts, Cedar policies,
tests. A few things are different - they are *your* files once installed. The
knowledge-graph ignore list depends on what your project builds, and the statusline
is a matter of taste. Those cannot ship as live code, because the installer would
then own a file you want to change. So they live here as copy-once seeds: the
installer drops them if they are absent, leaves them alone if they already exist,
and never re-reads them at runtime.

Do not confuse this folder with `governance/templates/`. That one holds doctrine
documents (constitution, agent rules, memory contract) that a project adopts as
rule-of-law. This folder holds two config files with no authority over anything.

## Contents

| File | Copied to | By | Purpose |
|---|---|---|---|
| `.graphifyignore` | `<project>/.graphifyignore` | `install.sh` step 2 | Path exclusions for the graphify knowledge-graph build: virtualenvs, `node_modules/`, build output, `.git/`, lockfiles, compiled binaries, graphify's own cache. Keeps the graph to source you wrote. |
| `statusline-command.sh` | `~/.claude/statusline-command.sh` | `install.sh` step 5 | Claude Code `statusLine` command. Prints two lines: `user@host:cwd`, then model name, context-window usage percent (green under 50, yellow 50-79, red 80+), and session cost in USD. |

Both copies are skipped when the destination file already exists, unless you pass
`--force` to `install.sh`. The statusline is also registered in
`~/.claude/settings.json` under `statusLine`, and only if that key is not already
set.

## Do you need this?

No. Neither file is load-bearing.

- Delete `.graphifyignore` (or never install it) and graphify still runs. It will
  index more than you want - dependency trees, build artifacts - which costs time
  and makes the graph noisier, but nothing breaks. `scripts/lifecycle/fresh.sh` treats it as
  removable and offers to delete it during a reset.
- Delete `statusline-command.sh` and Claude Code falls back to its default
  statusline. The policy gate, hooks, memory, and tests are all unaffected. If you
  already removed it but the settings entry remains, clear the `statusLine` key
  from `~/.claude/settings.json`.

`uninstall.sh` deliberately does not remove `.graphifyignore`, on the grounds that
by then it is your file and may contain your edits.

## Caveats

**The statusline is a personal preference, not a technical requirement.** It is the
repo owner's layout and colors. To change it, edit
`~/.claude/statusline-command.sh` directly after install; nothing reads the copy in
this folder again. To invert the color thresholds, change the two `-ge 80` and
`-ge 50` comparisons. To drop the hostname line, delete the first `printf`. To
remove the statusline entirely, delete the file and the `statusLine` key from
`~/.claude/settings.json`.

**The statusline needs `jq`.** Without it, every field falls back to its default and
you get `? | ctx: 0% | $0.0000`. It also assumes an ANSI-capable terminal and the
presence of `whoami` and `hostname`. The cost figure comes from Claude Code's own
JSON payload (`cost.total_cost_usd`), not from `ccusage`; `install.sh` installs
`ccusage` separately and the two are unrelated.

**The ignore list is opinionated toward Python and Node projects.** It says nothing
about Go, Rust, Java, or anything vendored under an unusual directory name. Add your
own patterns. It is plain glob-per-line, same shape as `.gitignore`.

**`scripts/lifecycle/self-update.sh` checks these files for local edits** before overwriting,
but the check compares repo-relative paths. A project that has no `templates/`
directory of its own will not be prompted, so an edited
`~/.claude/statusline-command.sh` is not covered by that diff. Keep a copy of your
version if you have customized it heavily.
