FROM ubuntu:24.04

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      curl \
      ca-certificates \
      git && \
    rm -rf /var/lib/apt/lists/*

# Install OpenCode via official install script
RUN curl -fsSL https://opencode.ai/install | bash && \
    ln -sf /root/.opencode/bin/opencode /usr/local/bin/opencode

WORKDIR /workspace
ENTRYPOINT ["opencode"]
