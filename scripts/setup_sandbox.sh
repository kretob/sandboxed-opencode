#!/usr/bin/env bash
# setup_sandbox.sh — Install Docker plus one or more container sandbox
# runtimes (gVisor and/or Kata Containers) for use with the opencode_*.sh
# wrapper scripts.
#
# Usage: ./scripts/setup_sandbox.sh [--gvisor] [--kata]
#
# Environment variables:
#   GVISOR_VERSION  - specific gVisor (runsc) apt package version to install.
#                      Defaults to "latest" (i.e. whatever is newest in the repo).
#   KATA_VERSION    - specific Kata Containers release tag to install
#                      (e.g. "3.32.0"). Defaults to "latest" (resolved via the
#                      GitHub Releases API).

set -euo pipefail

# ── Parse flags ────────────────────────────────────────────────────────────
INSTALL_GVISOR=false
INSTALL_KATA=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --gvisor)
      INSTALL_GVISOR=true
      shift
      ;;
    --kata)
      INSTALL_KATA=true
      shift
      ;;
    *)
      echo "ERROR: Unknown argument: $1"
      echo "Usage: $0 [--gvisor] [--kata]"
      exit 1
      ;;
  esac
done

if [[ "$INSTALL_GVISOR" == false && "$INSTALL_KATA" == false ]]; then
  echo "###############################################################################"
  echo "### WARNING: Neither --gvisor nor --kata was specified.                       #"
  echo "# No sandbox runtime will be installed. Docker's default 'runc' runtime       #"
  echo "# (unsandboxed) will be used unless you configure another runtime yourself.   #"
  echo "###############################################################################"
fi

GVISOR_VERSION="${GVISOR_VERSION:-latest}"
KATA_VERSION="${KATA_VERSION:-latest}"

# ── Shared prerequisites ────────────────────────────────────────────────────
sudo apt-get update && \
sudo apt-get install -y \
    apt-transport-https \
    ca-certificates \
    curl \
    gnupg \
    jq \
    zstd

if ! command -v docker &>/dev/null; then
  echo "Docker not found. Installing Docker..."
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/ubuntu noble stable" \
      | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
  sudo apt-get update && sudo apt-get install -y docker-ce docker-ce-cli containerd.io
else
  echo "Docker already installed, skipping."
fi

# ── gVisor (runsc) ───────────────────────────────────────────────────────────
install_gvisor() {
  echo "### Installing gVisor (runsc) ###"

  curl -fsSL https://gvisor.dev/archive.key | sudo gpg --dearmor -o /usr/share/keyrings/gvisor-archive-keyring.gpg
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/gvisor-archive-keyring.gpg] https://storage.googleapis.com/gvisor/releases release main" \
      | sudo tee /etc/apt/sources.list.d/gvisor.list > /dev/null

  sudo apt-get update
  if [[ "$GVISOR_VERSION" == "latest" ]]; then
    sudo apt-get install -y runsc
  else
    sudo apt-get install -y "runsc=${GVISOR_VERSION}"
  fi

  # Register the runtime
  sudo runsc install
  sudo systemctl reload docker

  echo "gVisor installed. Use OPENCODE_CONTAINER_RUNTIME=runsc (default) to enable it."
}

# ── Kata Containers ──────────────────────────────────────────────────────────
install_kata() {
  echo "### Installing Kata Containers ###"

  local resolved_version="$KATA_VERSION"
  if [[ "$resolved_version" == "latest" ]]; then
    resolved_version=$(curl -fsSL https://api.github.com/repos/kata-containers/kata-containers/releases/latest | jq -r '.tag_name')
    if [[ -z "$resolved_version" || "$resolved_version" == "null" ]]; then
      echo "ERROR: Failed to resolve latest Kata Containers version."
      exit 1
    fi
  fi

  local arch
  case "$(uname -m)" in
    x86_64)  arch="amd64" ;;
    aarch64) arch="arm64" ;;
    *)
      echo "ERROR: Unsupported architecture for Kata Containers: $(uname -m)"
      exit 1
      ;;
  esac

  local tarball="kata-static-${resolved_version}-${arch}.tar.zst"
  local download_url="https://github.com/kata-containers/kata-containers/releases/download/${resolved_version}/${tarball}"
  local tmp_dir
  tmp_dir=$(mktemp -d)

  echo "Downloading Kata Containers ${resolved_version} for ${arch}..."
  curl -fsSL -o "$tmp_dir/kata-static.tar.zst" "$download_url"

  echo "Extracting to /opt/kata..."
  sudo tar --zstd -xf "$tmp_dir/kata-static.tar.zst" -C /
  rm -rf "$tmp_dir"

  # Register the "kata" runtime with Docker via daemon.json.
  local daemon_json="/etc/docker/daemon.json"
  local kata_runtime_json
  kata_runtime_json=$(jq -n \
    '{"kata": {"runtimeType": "/opt/kata/runtime-rs/bin/containerd-shim-kata-v2", "options": {"ConfigPath": "/opt/kata/share/defaults/kata-containers/runtime-rs/configuration-qemu-runtime-rs.toml"}}}')

  if [[ -f "$daemon_json" ]]; then
    local merged
    merged=$(sudo jq --argjson kata "$kata_runtime_json" '.runtimes = ((.runtimes // {}) + $kata)' "$daemon_json")
    echo "$merged" | sudo tee "$daemon_json" > /dev/null
  else
    jq -n --argjson kata "$kata_runtime_json" '{"runtimes": $kata}' | sudo tee "$daemon_json" > /dev/null
  fi

  sudo systemctl restart docker

  if [[ ! -e /dev/kvm ]]; then
    echo "WARNING: /dev/kvm not found. Kata Containers requires hardware"
    echo "virtualization (KVM) to function correctly. See:"
    echo "  https://kata-containers.github.io/kata-containers/prerequisites/"
  fi

  echo "Kata Containers installed. Use OPENCODE_CONTAINER_RUNTIME=kata to enable it."
}

if [[ "$INSTALL_GVISOR" == true ]]; then
  install_gvisor
fi

if [[ "$INSTALL_KATA" == true ]]; then
  install_kata
fi
