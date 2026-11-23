FROM ubuntu:24.04 AS base

ARG OPENCODE_VERSION=2.2.6 # 1.18.33
ARG CLAUDE_VERSION=2.1.328

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      curl \
      ca-certificates \
      git \
      ripgrep \
      fd-find \
      jq \
      tree \
      unzip \
      sqlite3 \
      file \
      less \
      shellcheck \
      vim-tiny && \
    rm -rf /var/lib/apt/lists/*

# Non-root user — NO sudo granted.
# Pin a fixed UID/GID so it cannot collide with a user that already exists in
# the base image. The wrapper scripts pass --user with this same UID/GID at runtime.
ARG OPENCODE_UID=1000
ARG OPENCODE_GID=1000
RUN userdel -r ubuntu 2>/dev/null || true; \
    groupadd -g "$OPENCODE_GID" opencodeuser && \
    useradd -m -u "$OPENCODE_UID" -g "$OPENCODE_GID" -s /bin/bash opencodeuser

USER opencodeuser
WORKDIR /home/opencodeuser

#############################
# TARGET: CLAUDE CODE IMAGE #
#############################
FROM base AS claude
LABEL org.claude.egress="run via claude.sh for egress filtering"

RUN curl -fsSL https://claude.ai/install.sh -o /tmp/claude-install.sh && \
    bash /tmp/claude-install.sh "$CLAUDE_VERSION" && \
    rm /tmp/claude-install.sh

# The native installer links ~/.local/bin/claude to its versioned binary.
# The wrapper mounts an isolated writable HOME for settings, history, and cache.
RUN mkdir -p /home/opencodeuser/claude-home && \
    test -x /home/opencodeuser/.local/bin/claude && \
    chmod -R go-w /home/opencodeuser && \
    chmod 0555 /home/opencodeuser/.local/bin/claude

ENV PATH="/home/opencodeuser/.local/bin:${PATH}" \
    EDITOR=vi \
    VISUAL=vi

WORKDIR /workspace
ENTRYPOINT ["/home/opencodeuser/.local/bin/claude"]

###########################
# TARGET: OPEN CODE IMAGE #
###########################
FROM base AS opencode
LABEL org.opencode.egress="run via opencode.sh for egress filtering"

# Install a reviewed OpenCode release via the official install script.

RUN curl -fsSL https://opencode.ai/v2/install | bash -s -- --version "$OPENCODE_VERSION" --no-modify-path

# Pre-create runtime state/cache dirs. Everything under $HOME is owned by
# opencodeuser (the runtime --user). Only the mutable state/cache dirs are writable.
RUN mkdir -p \
      /home/opencodeuser/.local/share/opencode \
      /home/opencodeuser/.cache/opencode && \
    chmod -R go-w /home/opencodeuser && \
    chmod 0700 \
      /home/opencodeuser/.local/share/opencode \
      /home/opencodeuser/.cache/opencode && \
    chmod 0555 /home/opencodeuser/.opencode/bin/opencode

# Ensure the binary is on PATH and vi is default editor
ENV PATH="/home/opencodeuser/.opencode/bin:${PATH}" \
    EDITOR=vi \
    VISUAL=vi

WORKDIR /workspace
ENTRYPOINT ["opencode"]
