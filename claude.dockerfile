FROM ubuntu:24.04

LABEL org.claude.egress="run via claude.sh for egress filtering"

ARG CLAUDE_VERSION=2.1.300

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

# Install the pinned Claude Code release via the official install script.
RUN curl -fsSL https://claude.ai/install.sh -o /tmp/claude-install.sh && \
    bash /tmp/claude-install.sh "$CLAUDE_VERSION" && \
    rm /tmp/claude-install.sh

# The native installer links ~/.local/bin/claude to its versioned binary.
# The wrapper mounts an isolated writable HOME for settings, history, and cache.
RUN mkdir -p /home/opencodeuser/claude-home && \
    test -x /home/opencodeuser/.local/bin/claude && \
    chmod -R go-w /home/opencodeuser && \
    chmod 0555 /home/opencodeuser/.local/bin/claude

# Ensure the binary is on PATH and vi is default editor
ENV PATH="/home/opencodeuser/.local/bin:${PATH}" \
    EDITOR=vi \
    VISUAL=vi

WORKDIR /workspace
ENTRYPOINT ["/home/opencodeuser/.local/bin/claude"]
