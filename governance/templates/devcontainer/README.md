# Claude Code devcontainer template

These files get copied into a target project's `.devcontainer/` directory by `scripts/lifecycle/preflight-devcontainer-init.sh` (run from the claude_preflight repo).

The result is a VS Code "Reopen in Container" experience that boots a fully-tooled Claude Code dev environment with the preflight bundle pre-installed.

## Install into a target project

From inside the claude_preflight repo:
```bash
./scripts/lifecycle/preflight-devcontainer-init.sh /path/to/your/project
```

This drops 5 files into `/path/to/your/project/.devcontainer/`:

| File | What it does |
|---|---|
| `Dockerfile` | Ubuntu 24.04 + claude user (NOPASSWD sudo) + Rust + Cedar + Cedar + Node + claude/codex/gh CLIs + tmux/ripgrep/jq/fzf/bat |
| `devcontainer.json` | VS Code spec - references the Dockerfile, mounts named volumes for auth persistence, lists extensions |
| `bootstrap.sh` | Installed as `preflight-bootstrap` on PATH; idempotent first-run setup |
| `settings.json.template` | Seed for `~/.claude/settings.json` (hooks slot populated by install.sh) |
| `README.md` | This file - committed alongside so teammates see the why |

Commit `.devcontainer/` to your project's git history, then anyone can open the repo in VS Code and `F1` → `Dev Containers: Reopen in Container`.

## First-build flow

1. VS Code builds the Dockerfile (~10 min - Cedar from cargo dominates at ~7-8 min).
2. `postCreateCommand: preflight-bootstrap --post-create` runs non-interactively: generates `~/.ssh/id_ed25519`, seeds `~/.claude/settings.json`.
3. `postAttachCommand: preflight-bootstrap --hint` prints a one-line reminder on every shell open until setup is done.
4. Open a terminal in the container and run:
   ```bash
   preflight-bootstrap
   ```
   Interactive steps: `gh auth login --web` → push SSH key to GitHub → `claude /login` prompt → fetch + run `install.sh` from GitHub in `/workspace` if it's a git repo.

## What `preflight-bootstrap` does

| Step | Idempotent? | Interactive? |
|---|---|---|
| 1. `ed25519` SSH key at `~/.ssh/id_ed25519` | yes | no |
| 2. `gh auth login` then `gh ssh-key add` | yes | yes (browser auth) |
| 3. Seed `~/.claude/settings.json` from template | yes | no |
| 4. Prompt for `claude /login` (on first `claude` run) | yes | yes |
| 5. `curl …/install.sh \| bash` in `$PWD` (if git repo) | yes | no |

Marker at `~/.preflight-bootstrap-done`. Delete to re-run all steps.

Sub-commands:
- `preflight-bootstrap --post-create` - non-interactive only (used by `devcontainer.json`)
- `preflight-bootstrap --hint` - one-line status reminder (cheap; safe to run every shell)
- `preflight-bootstrap --interactive` (default) - run everything

## Plain Docker (no VS Code)

```bash
cd /path/to/your/project
docker build -t claude-preflight-dev .devcontainer/
docker run -it --rm \
  -v "${PWD}:/workspace" \
  -v claude-home:/home/claude/.claude \
  -v claude-ssh:/home/claude/.ssh \
  -v claude-gh:/home/claude/.config/gh \
  claude-preflight-dev
# inside container:
preflight-bootstrap
```

Named volumes (`claude-home`, `claude-ssh`, `claude-gh`) persist auth state across rebuilds - `docker volume ls` to inspect; `docker volume rm` to reset.

## Build args (override at build time)

```bash
docker build \
  --build-arg USERNAME=myname \
  --build-arg USER_UID=1000 \
  --build-arg USER_GID=1000 \
  --build-arg GIT_NAME="Real Name" \
  --build-arg GIT_EMAIL="me@example.com" \
  -t claude-preflight-dev .devcontainer/
```

## Env overrides for `preflight-bootstrap`

- `PREFLIGHT_INSTALL_URL` - alternate install.sh URL (default: `https://raw.githubusercontent.com/JKSNS/claude_preflight/main/install.sh`)
- `KEY_COMMENT` - comment on the generated SSH key (default: `${USER}@$(hostname)-preflight`)

## What's NOT baked in

- **No GitHub credentials** - `gh auth login` at first run.
- **No Anthropic auth** - `claude /login` at first run.
- **No SSH key** - generated at first run; pushed to GitHub via `gh ssh-key add`.
- **No claude_preflight repo snapshot** - install.sh pulled fresh from GitHub each first-run so the image stays generic and the bundle stays current.

These are deliberate - secrets never live in the image layer.

## Re-running setup

```bash
rm ~/.preflight-bootstrap-done && preflight-bootstrap
```

## Updating the template

When the template changes (in the claude_preflight repo's `governance/templates/devcontainer/`), consumers re-sync with:
```bash
# from inside the claude_preflight repo:
./scripts/lifecycle/preflight-devcontainer-init.sh --force /path/to/your/project
```
The `--force` flag overwrites existing `.devcontainer/*` files.
