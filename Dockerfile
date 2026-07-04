FROM ubuntu:24.04

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      curl \
      ca-certificates \
      git && \
    rm -rf /var/lib/apt/lists/*

# Non-root user — NO sudo granted
RUN useradd -m -s /bin/bash opencodeuser

USER opencodeuser
WORKDIR /home/opencodeuser

# Install OpenCode via official install script
RUN curl -fsSL https://opencode.ai/install | bash

# Ensure the binary is on PATH
ENV PATH="/home/opencodeuser/.opencode/bin:${PATH}"

WORKDIR /workspace
ENTRYPOINT ["opencode"]
