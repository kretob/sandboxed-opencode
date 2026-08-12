#!/usr/bin/env bash
#################################### opencode.sh ################################
# opencode.sh — Run OpenCode in a gVisor-sandboxed Docker container
# Usage: ./opencode.sh [-d mounted-dir] [--runtime runtime] [--provider litellm|gcp]
#                       [--config-dir dir] [--uid uid] [--gid gid] [opencode arguments...]
# Place this script in your PATH (e.g. ~/bin/opencode) for global access.

set -euo pipefail

# ── Resolve repo root (handles symlinked install, e.g. ~/bin/opencode) ───────
REPO_ROOT="$(dirname "$(readlink -f "$0")")"
source "$REPO_ROOT/lib/param_parsing.sh"

# ── Config ────────────────────────────────────────────────────────────────────
IMAGE="opencode-local"
CONTAINER_HOME_DIR="/home/opencodeuser"

RUNTIME="${OPENCODE_CONTAINER_RUNTIME:-runsc}"
PROVIDER_TYPE="${OPENCODE_PROVIDER_TYPE:-litellm}"
OPENCODE_CONFIG="${OPENCODE_CONFIG:-$HOME/.config/opencode}"
WORKSPACE_DIR="${OPENCODE_WORKSPACE_DIR:-$(pwd)}"
CONTAINER_UID="${OPENCODE_CONTAINER_UID:-1000}"
CONTAINER_GID="${OPENCODE_CONTAINER_GID:-1000}"

parse_script_args "$@"

# ── Define volumes and envs ───────────────────────────────────────────────────
volumes=(-v "$WORKSPACE_DIR:/workspace" -v "$OPENCODE_CONFIG:$CONTAINER_HOME_DIR/.config/opencode:ro")
envs=(-e "HOME=$CONTAINER_HOME_DIR" -e "OPENCODE_CONFIG_ROOT=$CONTAINER_HOME_DIR/.config/opencode")

if [[ "$PROVIDER_TYPE" == "litellm" ]]; then
  validate_litellm_params
  volumes+=(-v "$KEY_TMPFILE:$CONTAINER_HOME_DIR/.secrets/litellm-key:ro")
  envs+=(-e "LITE_LLM_BASE_URL=$LITE_LLM_BASE_URL")
elif [[ "$PROVIDER_TYPE" == "gcp" ]]; then
  GCP_ADC="$HOME/.config/gcloud/application_default_credentials.json"
  validate_gcp_params
  volumes+=(-v "$GCP_ADC:/gcp/adc.json:ro")
  envs+=(
    -e "GOOGLE_APPLICATION_CREDENTIALS=/gcp/adc.json" \
    -e "GOOGLE_CLOUD_PROJECT=$GOOGLE_CLOUD_PROJECT" \
    -e "GOOGLE_VERTEX_LOCATION=$GOOGLE_VERTEX_LOCATION" \
  )
fi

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
  "${volumes[@]}" \
  "${envs[@]}" \
  "$IMAGE" "${PASSTHROUGH_ARGS[@]}"
