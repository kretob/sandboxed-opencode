#!/usr/bin/env bash
#################################### LiteLLM ###################################
# opencode_litellm.sh — Run OpenCode in a gVisor-sandboxed Docker container
# Usage: ./opencode_litellm.sh [-d mounted-dir] [opencode arguments...]
# Place this script in your PATH (e.g. ~/bin/opencode) for global access.

set -euo pipefail

# ── Config ────────────────────────────────────────────────────────────────────
IMAGE="opencode-local"
RUNTIME="${OPENCODE_CONTAINER_RUNTIME:-runsc}"
OPENCODE_CONFIG="${OPENCODE_CONFIG:-$HOME/.config/opencode}"
WORKSPACE_DIR="$(pwd)"
CONTAINER_HOME_DIR="/home/opencodeuser"

# ── Parse optional --dir / -d argument ───────────────────────────────────────
PASSTHROUGH_ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -d|--dir)
      [[ -z "${2:-}" ]] && { echo "ERROR: --dir requires a path argument."; exit 1; }
      WORKSPACE_DIR="$(realpath "$2")"
      shift 2
      ;;
    *)
      PASSTHROUGH_ARGS+=("$1")
      shift
      ;;
  esac
done

# ── Ensure Lite LMM base url and API key ENVs are set ─────────────────────────
if [[ -z "${LITE_LLM_BASE_URL:-}" ]]; then
  echo "ERROR: 'LITE_LLM_BASE_URL' is not set."
  exit 1
fi

if [[ -z "${LITE_LLM_API_KEY:-}" ]]; then
  echo "ERROR: 'LITE_LLM_API_KEY' is not set."
  exit 1
fi

# ── Ensure config dir + opencode.json exist ───────────────────────────────────
mkdir -p "$OPENCODE_CONFIG"
if [[ ! -f "$OPENCODE_CONFIG/opencode.json" ]]; then
  echo "WARNING: No opencode.json found. Create $OPENCODE_CONFIG/opencode.json"
fi

# ── Run ───────────────────────────────────────────────────────────────────────
exec sudo docker run --rm -it \
  --runtime="$RUNTIME" \
  --user "$(id -u):$(id -g)" \
  --cpus="2.0" \
  --memory="4g" \
  --memory-reservation="2g" \
  --memory-swap="4g" \
  --security-opt=no-new-privileges \
  --cap-drop=ALL \
  --pids-limit=256 \
  -v "$WORKSPACE_DIR:/workspace" \
  -v "$OPENCODE_CONFIG:$CONTAINER_HOME_DIR/.config/opencode:ro" \
  -e "HOME=$CONTAINER_HOME_DIR" \
  -e "OPENCODE_CONFIG_ROOT=$CONTAINER_HOME_DIR/.config/opencode" \
  -e "LITE_LLM_API_KEY=$LITE_LLM_API_KEY" \
  -e "LITE_LLM_BASE_URL=$LITE_LLM_BASE_URL" \
  "$IMAGE" "${PASSTHROUGH_ARGS[@]}"
