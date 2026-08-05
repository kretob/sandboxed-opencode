#!/usr/bin/env bash
################################# Google Vertex ################################
# opencode_google_vertex.sh — Run OpenCode in a gVisor-sandboxed Docker container
# Usage: ./opencode_google_vertex.sh [-d mounted-dir] [opencode arguments...]
# Place this script in your PATH (e.g. ~/bin/opencode) for global access.

set -euo pipefail

# ── Config ────────────────────────────────────────────────────────────────────
IMAGE="opencode-local"
RUNTIME="${OPENCODE_CONTAINER_RUNTIME:-runsc}"
GCP_ADC="$HOME/.config/gcloud/application_default_credentials.json"
OPENCODE_CONFIG="${OPENCODE_CONFIG:-$HOME/.config/opencode}"
WORKSPACE_DIR="$(pwd)"
CONTAINER_HOME_DIR="/home/opencodeuser"
# UID/GID the container runs as. Must match the baked-in `opencodeuser` in the
# Dockerfile (default 1000:1000) so the container HOME is owned by the runtime
# user — no world-writable (0777) home dir is required. Override only if you
# rebuilt the image with different OPENCODE_UID/OPENCODE_GID build args.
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

# ── Validation ────────────────────────────────────────────────────────────────
if [[ ! -f "$GCP_ADC" ]]; then
  echo "ERROR: GCP Application Default Credentials not found at:"
  echo "  $GCP_ADC"
  echo "Run: gcloud auth application-default login"
  exit 1
fi

if [[ -z "${GOOGLE_CLOUD_PROJECT:-}" ]]; then
  echo "ERROR: GOOGLE_CLOUD_PROJECT is not set."
  echo "Run: export GOOGLE_CLOUD_PROJECT=<your-project-id>"
  exit 1
fi

# ── Ensure vertex location is defined in env or config ────────────────────────
if [[ -z "${GOOGLE_VERTEX_LOCATION:-}" ]]; then
  CONFIG_FILE="$OPENCODE_CONFIG/opencode.json"
  if [[ -f "$CONFIG_FILE" ]]; then
    PARSED_LOCATION=$(grep -oP '"location"\s*:\s*"\K[^"]+' "$CONFIG_FILE" || true)
    if [[ -n "$PARSED_LOCATION" ]]; then
      GOOGLE_VERTEX_LOCATION="$PARSED_LOCATION"
    else
      echo "ERROR: GOOGLE_VERTEX_LOCATION is not set."
      echo "Tried to retrieve location from config file at:"
      echo "  $CONFIG_FILE"
      echo "but failed to parse a value from the 'location' key."
      exit 1
    fi
  else
    echo "ERROR: GOOGLE_VERTEX_LOCATION is not set."
    echo "Tried to retrieve location from config file at:"
    echo "  $CONFIG_FILE"
    echo "but the configuration file does not exist."
    exit 1
  fi
fi

# ── Ensure config dir + opencode.json exist ───────────────────────────────────
mkdir -p "$OPENCODE_CONFIG"
if [[ ! -f "$OPENCODE_CONFIG/opencode.json" ]]; then
  echo "WARNING: No opencode.json found. Create $OPENCODE_CONFIG/opencode.json"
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
  -v "$WORKSPACE_DIR:/workspace" \
  -v "$OPENCODE_CONFIG:$CONTAINER_HOME_DIR/.config/opencode:ro" \
  -v "$GCP_ADC:/gcp/adc.json:ro" \
  -e "HOME=$CONTAINER_HOME_DIR" \
  -e "OPENCODE_CONFIG_ROOT=$CONTAINER_HOME_DIR/.config/opencode" \
  -e "GOOGLE_APPLICATION_CREDENTIALS=/gcp/adc.json" \
  -e "GOOGLE_CLOUD_PROJECT=$GOOGLE_CLOUD_PROJECT" \
  -e "GOOGLE_VERTEX_LOCATION=$GOOGLE_VERTEX_LOCATION" \
  "$IMAGE" "${PASSTHROUGH_ARGS[@]}"
