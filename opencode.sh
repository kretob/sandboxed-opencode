#!/usr/bin/env bash
#################################### opencode.sh ################################
# opencode.sh — Run OpenCode in a gVisor-sandboxed Docker container
# Usage: ./opencode.sh [-d mounted-dir] [--runtime runtime] [--provider litellm|gcp]
#                       [--config-dir dir] [--uid uid] [--gid gid]
#                       [--no-egress-filter] [--egress-allowlist path] [opencode arguments...]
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
EGRESS_FILTER="${OPENCODE_EGRESS_FILTER:-1}"
EGRESS_ALLOWLIST="${OPENCODE_EGRESS_ALLOWLIST:-$REPO_ROOT/egress/allowlist.conf}"
GW_IMAGE="opencode-egress-gw"

parse_script_args "$@"

# ── Combined EXIT cleanup ──────────────────────────────────────────────────────
# Both the litellm key temp file and the egress gateway/network (if created)
# must be cleaned up on exit. A single handler is used so neither cleanup
# path silently clobbers the other.
NET=""
GW=""
cleanup() {
  if [[ -n "${KEY_TMPFILE:-}" ]]; then
    shred -u "$KEY_TMPFILE" 2>/dev/null || true
    rm -f "$KEY_TMPFILE"
  fi
  if [[ -n "$GW" ]]; then
    sudo docker rm -f "$GW" >/dev/null 2>&1 || true
  fi
  if [[ -n "$NET" ]]; then
    sudo docker network rm "$NET" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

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

# ── Common hardened docker run flags (shared by both egress paths) ───────────
run_flags=(
  --rm -it
  --runtime="$RUNTIME"
  --user "$CONTAINER_UID:$CONTAINER_GID"
  --cpus="2.0"
  --memory="4g"
  --memory-reservation="2g"
  --memory-swap="4g"
  --security-opt=no-new-privileges
  --cap-drop=ALL
  --pids-limit=256
)

# ── Egress allowlist gateway (default-on) ─────────────────────────────────────
if [[ "$EGRESS_FILTER" == "0" ]]; then
  echo -e "\033[1mWARNING: Egress filtering is DISABLED (--no-egress-filter). The container has unrestricted outbound network access.\033[0m" >&2

  status=0
  sudo docker run "${run_flags[@]}" \
    "${volumes[@]}" \
    "${envs[@]}" \
    "$IMAGE" "${PASSTHROUGH_ARGS[@]}" || status=$?
  exit "$status"
fi

# ── EGRESS_FILTER=1 (default): route all egress through the squid gateway ────
if [[ ! -s "$EGRESS_ALLOWLIST" ]]; then
  echo "ERROR: Egress allowlist not found or empty: $EGRESS_ALLOWLIST" >&2
  echo "Create/populate it, or pass --no-egress-filter to disable egress filtering." >&2
  exit 1
fi

# Build the gateway image on demand.
if ! sudo docker image inspect "$GW_IMAGE" >/dev/null 2>&1; then
  sudo docker build -t "$GW_IMAGE" "$REPO_ROOT/egress/gateway"
fi

NET="opencode-egress-net-$$"
GW="opencode-egress-gw-$$"

# Internal-only network: no route out except via the gateway sidecar.
sudo docker network create --internal "$NET" >/dev/null

# Gateway sidecar starts on the default bridge (has internet access).
sudo docker run -d --rm --name "$GW" \
  --cap-drop=ALL --security-opt=no-new-privileges \
  -v "$EGRESS_ALLOWLIST:/etc/opencode/allowlist.conf:ro" \
  "$GW_IMAGE" >/dev/null

# Attach the gateway to the internal network as well, so opencode can reach
# it by container name via Docker's embedded DNS.
sudo docker network connect "$NET" "$GW"
GW_IP="$(sudo docker inspect -f "{{(index .NetworkSettings.Networks \"$NET\").IPAddress}}" "$GW")"

# Wait for squid to be ready before starting opencode, to avoid a race on the
# first outbound request.
for _ in $(seq 1 20); do
  if sudo docker logs "$GW" 2>&1 | grep -q "Accepting HTTP Socket connections"; then
    break
  fi
  sleep 0.5
done

envs+=(
  -e "HTTPS_PROXY=http://$GW_IP:3128"
  -e "HTTP_PROXY=http://$GW_IP:3128"
  -e "https_proxy=http://$GW_IP:3128"
  -e "http_proxy=http://$GW_IP:3128"
  -e "NO_PROXY=localhost,127.0.0.1"
  -e "no_proxy=localhost,127.0.0.1"
)

status=0
sudo docker run "${run_flags[@]}" \
  --network "$NET" \
  "${volumes[@]}" \
  "${envs[@]}" \
  "$IMAGE" "${PASSTHROUGH_ARGS[@]}" || status=$?
exit "$status"
