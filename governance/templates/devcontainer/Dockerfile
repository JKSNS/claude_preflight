# Devcontainer template for a Claude Code project - copied into a target
# project's .devcontainer/ by `scripts/lifecycle/preflight-devcontainer-init.sh`.
#
# This is NOT the Dockerfile for claude_preflight itself. It's a template
# that gets placed in `<your-project>/.devcontainer/Dockerfile`. Build context
# is `.devcontainer/` (the VS Code default for devcontainer.json's `build`).
#
# What it bakes in: claude user (NOPASSWD sudo), Rust + Cedar CLI, Node,
# gh CLI, claude + codex CLIs, tmux + ripgrep/jq/fzf/bat/vim/htop niceties.
#
# What it does NOT bake in: secrets (ssh key, gh auth, claude login) and
# the preflight repo itself. The preflight bundle is installed at first
# bootstrap run via the canonical install.sh one-liner - that way the image
# always pulls the current bundle instead of pinning a snapshot.

FROM ubuntu:24.04

ARG USERNAME=claude
ARG USER_UID=1001
ARG USER_GID=1001
ARG GIT_NAME="claude"
ARG GIT_EMAIL="claude@devcontainer.local"

ENV DEBIAN_FRONTEND=noninteractive \
    TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    PATH=/home/${USERNAME}/.local/bin:/home/${USERNAME}/.npm-global/bin:/home/${USERNAME}/.cargo/bin:/usr/local/go/bin:${PATH}

# ----- system packages: tools + niceties -----
RUN apt-get update && apt-get install -y --no-install-recommends \
    sudo curl wget git ca-certificates gnupg openssh-client \
    tmux vim less htop unzip zip \
    jq ripgrep fzf bat \
    python3 python3-pip python3-venv \
    build-essential pkg-config libssl-dev \
    locales tzdata \
    && rm -rf /var/lib/apt/lists/*

# locale (matches ENV above)
RUN locale-gen C.UTF-8

# ----- GitHub CLI -----
RUN curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
    | tee /usr/share/keyrings/githubcli-archive-keyring.gpg >/dev/null \
    && chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
       > /etc/apt/sources.list.d/github-cli.list \
    && apt-get update && apt-get install -y --no-install-recommends gh \
    && rm -rf /var/lib/apt/lists/*

# ----- Node.js (for claude code + codex CLIs) -----
RUN curl -fsSL https://deb.nodesource.com/setup_22.x | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && rm -rf /var/lib/apt/lists/*

# ----- claude user with passwordless sudo (root wheel equivalent) -----
RUN groupadd --gid ${USER_GID} ${USERNAME} \
    && useradd --uid ${USER_UID} --gid ${USER_GID} -m -s /bin/bash ${USERNAME} \
    && echo "${USERNAME} ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/${USERNAME} \
    && chmod 0440 /etc/sudoers.d/${USERNAME}

USER ${USERNAME}
WORKDIR /home/${USERNAME}

# ----- Rust + Cedar CLI (cargo install - slow but produces a reliable binary) -----
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --default-toolchain stable --profile minimal \
    && . "$HOME/.cargo/env" \
    && cargo install cedar-policy-cli --locked \
    && cedar --version

# ----- npm-global prefix (no sudo for npm) -----
RUN mkdir -p /home/${USERNAME}/.npm-global \
    && npm config set prefix /home/${USERNAME}/.npm-global

# ----- Claude Code + Codex CLIs -----
RUN npm install -g @anthropic-ai/claude-code @openai/codex \
    && claude --version && codex --version

# ----- git identity (override at build with --build-arg) -----
RUN git config --global user.name "${GIT_NAME}" \
    && git config --global user.email "${GIT_EMAIL}" \
    && git config --global init.defaultBranch main \
    && git config --global pull.rebase false

# ----- bootstrap + settings template on PATH (build context = .devcontainer/) -----
USER root
COPY --chown=root:root bootstrap.sh /usr/local/bin/preflight-bootstrap
COPY --chown=root:root settings.json.template /usr/local/share/preflight/settings.json.template
RUN chmod 0755 /usr/local/bin/preflight-bootstrap \
    && chmod 0644 /usr/local/share/preflight/settings.json.template
USER ${USERNAME}

# ----- shell niceties: aliases + PATH already in ENV -----
RUN { \
        echo '# claude_preflight devcontainer'; \
        echo 'alias ll="ls -la"'; \
        echo 'alias gs="git status"'; \
        echo 'export PATH="$HOME/.cargo/bin:$HOME/.npm-global/bin:$HOME/.local/bin:$PATH"'; \
        echo '[ -t 1 ] && { [ -f "$HOME/.preflight-bootstrap-done" ] || preflight-bootstrap --hint; }'; \
    } >> /home/${USERNAME}/.bashrc

WORKDIR /workspace
CMD ["/bin/bash"]
