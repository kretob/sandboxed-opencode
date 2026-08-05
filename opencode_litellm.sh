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
CONTAINER_UID="${OPENCODE_CONTAINER_UID:-1000}"
CONTAINER_GID="${OPENCODE_CONTAINER_GID:-1000}"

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


# ── Ensure config dir + opencode.json exist ───────────────────────────────────
mkdir -p "$OPENCODE_CONFIG"
if [[ ! -f "$OPENCODE_CONFIG/opencode.json" ]]; then
  echo "WARNING: No opencode.json found. Create $OPENCODE_CONFIG/opencode.json"
fi

# ── API key injection ──────────────────────────────────────────────────────────
if [[ -z "${API_KEY_CMD:-}" ]]; then
  api_key_cmd_array=(printf '%s' "${LITE_LLM_API_KEY:?ERROR: Set ENV \'LITE_LLM_API_KEY\' or \'API_KEY_CMD\' to inject api-key}")
else
  # shellcheck disable=SC2206
  api_key_cmd_array=(${API_KEY_CMD})
fi

KEY_TMPFILE=$(mktemp -p /dev/shm opencode-key.XXXXXX)
chmod 600 "$KEY_TMPFILE"
trap 'shred -u "$KEY_TMPFILE" 2>/dev/null; rm -f "$KEY_TMPFILE"' EXIT

"${api_key_cmd_array[@]}" > "$KEY_TMPFILE"

# ── Run ───────────────────────────────────────────────────────────────────────
exec sudo docker run --rm -it \
  --runtime="$RUNTIME" \
  --user "$CONTAINER_UID:$CONTAINER_GID" \
  --cpus="2.0" \
  --memory="4g" \
  --memory-reservation="2g" \
  --memory-swap="4g" \
  --security-opt=no-new-privileges \
  --cap-drop=ALL \
  --pids-limit=256 \
  -v "$WORKSPACE_DIR:/workspace" \
  -v "$OPENCODE_CONFIG:$CONTAINER_HOME_DIR/.config/opencode:ro" \
  -v "$KEY_TMPFILE:$CONTAINER_HOME_DIR/.secrets/litellm-key:ro" \
  -e "HOME=$CONTAINER_HOME_DIR" \
  -e "OPENCODE_CONFIG_ROOT=$CONTAINER_HOME_DIR/.config/opencode" \
  -e "LITE_LLM_BASE_URL=$LITE_LLM_BASE_URL" \
  "$IMAGE" "${PASSTHROUGH_ARGS[@]}"
