#!/usr/bin/env bash
#################################### opencode.sh ################################
# opencode.sh — Run OpenCode in a gVisor-sandboxed Docker container
# Usage: ./opencode.sh [-d mounted-dir] [--runtime runtime] [--provider litellm|gcp]
#                       [--config-dir dir] [--uid uid] [--gid gid]
#                       [--mount-ro dir] [--mount-rw dir]
#                       [--mount-ro-as dir name] [--mount-rw-as dir name]
#                       [--no-egress-filter] [--egress-allowlist path] [opencode arguments...]
# Place this script in your PATH (e.g. ~/bin/opencode) for global access.

set -euo pipefail

# ── Resolve repo root (handles symlinked install, e.g. ~/bin/opencode) ───────
REPO_ROOT="$(dirname "$(readlink -f "$0")")"
source "$REPO_ROOT/lib/param_parsing.sh"
source "$REPO_ROOT/lib/session_cleanup.sh"
source "$REPO_ROOT/lib/egress_filter_setup.sh"

# ── Config ────────────────────────────────────────────────────────────────────
IMAGE="opencode-local" # "opencode-v1-local"
CONTAINER_HOME_DIR="/home/opencodeuser"
GATEWAY_IMAGE="opencode-egress-gw"

RUNTIME="${OPENCODE_CONTAINER_RUNTIME:-runsc}"
PROVIDER_TYPE="${OPENCODE_PROVIDER_TYPE:-litellm}"
OPENCODE_CONFIG="${OPENCODE_CONFIG:-$HOME/.config/opencode}"
WORKSPACE_DIR="${OPENCODE_WORKSPACE_DIR:-$(pwd)}"
CONTAINER_UID="${OPENCODE_CONTAINER_UID:-1000}"
CONTAINER_GID="${OPENCODE_CONTAINER_GID:-1000}"
EGRESS_FILTER="${OPENCODE_EGRESS_FILTER:-1}"
EGRESS_ALLOWLIST="${OPENCODE_EGRESS_ALLOWLIST:-$REPO_ROOT/egress/allowlist.conf}"

parse_script_args "$@"

# ── Combined EXIT cleanup ──────────────────────────────────────────────────────
# litellm key temp file and egress gateway/network must be cleaned up on exit.
NET=""
GATEWAY_CONTAINER=""
cleanup() {
  end_sandbox_session
  if [[ -n "${KEY_TMPFILE:-}" ]]; then
    shred -u "$KEY_TMPFILE" 2>/dev/null || true
    rm -f "$KEY_TMPFILE"
  fi
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

# ── Define volumes and envs ───────────────────────────────────────────────────
volumes=(-v "$WORKSPACE_DIR:/workspace" -v "$OPENCODE_CONFIG:$CONTAINER_HOME_DIR/.config/opencode")
append_extra_mounts
envs=(-e "HOME=$CONTAINER_HOME_DIR" -e "OPENCODE_CONFIG_ROOT=$CONTAINER_HOME_DIR/.config/opencode")

if [[ "$PROVIDER_TYPE" == "litellm" ]]; then
  validate_litellm_params
  volumes+=(-v "$KEY_TMPFILE:$CONTAINER_HOME_DIR/.secrets/litellm-key:ro")
  envs+=(
    -e "LITE_LLM_BASE_URL=$LITE_LLM_BASE_URL" \
    -e "OPENCODE_DISABLE_FREE_MODELS=1"
  )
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
begin_sandbox_session
run_flags+=("${SESSION_LABELS[@]}" --label "$SANDBOX_ROLE_LABEL=sandbox")
if [[ "$EGRESS_FILTER" == "0" ]]; then
  echo -e "\033[1mWARNING: Egress filtering is DISABLED (--no-egress-filter). The container has unrestricted outbound network access.\033[0m" >&2

  # ── Run without gateway and full internet access ──────────────────
  status=0
  sudo docker run "${run_flags[@]}" \
    "${volumes[@]}" \
    "${envs[@]}" \
    "$IMAGE" "${PASSTHROUGH_ARGS[@]}" {SANDBOX_LOCK_FD}>&- || status=$?
  exit "$status"
fi

# ── EGRESS_FILTER=1 (default): route all egress through the squid gateway ────
validate_egress_params
build_egress_gateway_image
start_egress_gateway   # sets NET, GATEWAY_CONTAINER, GATEWAY_IP

envs+=(
  -e "HTTPS_PROXY=http://$GATEWAY_IP:3128"
  -e "https_proxy=http://$GATEWAY_IP:3128"
  -e "NO_PROXY=localhost,127.0.0.1"
  -e "no_proxy=localhost,127.0.0.1"
)

# ── Run with gateway and restrected internet access ──────────────────────────────
status=0
sudo docker run "${run_flags[@]}" \
  --network "$NET" \
  "${volumes[@]}" \
  "${envs[@]}" \
  "$IMAGE" "${PASSTHROUGH_ARGS[@]}" {SANDBOX_LOCK_FD}>&- || status=$?
exit "$status"
