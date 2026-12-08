#!/usr/bin/env bash
# Run Claude Code inside the same hardened, egress-filtered sandbox as OpenCode.
# Usage: claude.sh [wrapper options] -- [claude arguments...]
# Extra directories: --mount-ro dir, --mount-rw dir,
#                    --mount-ro-as dir name, --mount-rw-as dir name

set -euo pipefail

REPO_ROOT="$(dirname "$(readlink -f "$0")")"
source "$REPO_ROOT/lib/param_parsing.sh"
# shellcheck source=lib/session_cleanup.sh
source "$REPO_ROOT/lib/session_cleanup.sh"
# shellcheck source=lib/egress_filter_setup.sh
source "$REPO_ROOT/lib/egress_filter_setup.sh"

IMAGE="claude-local"
GATEWAY_IMAGE="opencode-egress-gw" # Used by the sourced egress library.
CONTAINER_HOME_DIR="/home/opencodeuser/claude-home"
KEY_PATH="/home/opencodeuser/.secrets/litellm-key"

RUNTIME="${CLAUDE_CONTAINER_RUNTIME:-runsc}"
CLAUDE_CONFIG="${CLAUDE_SANDBOX_CONFIG:-$HOME/.config/claude}"
WORKSPACE_DIR="${CLAUDE_WORKSPACE_DIR:-$(pwd)}"
CONTAINER_UID="${CLAUDE_CONTAINER_UID:-1000}"
CONTAINER_GID="${CLAUDE_CONTAINER_GID:-1000}"
EGRESS_FILTER="${CLAUDE_EGRESS_FILTER:-1}"
EGRESS_ALLOWLIST="${CLAUDE_EGRESS_ALLOWLIST:-$REPO_ROOT/egress/allowlist.conf}"

# Wrapper flags must precede --; everything after it belongs to Claude.
PASSTHROUGH_ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --)
      shift
      PASSTHROUGH_ARGS=("$@")
      break
      ;;
    --mount-ro|--mount-rw|--mount-ro-as|--mount-rw-as)
      parse_extra_mount_arg "$@"
      shift "$EXTRA_MOUNT_ARG_COUNT"
      ;;
    -d|--dir|--runtime|--config-dir|--uid|--gid|--egress-allowlist)
      flag="$1"
      if [[ $# -lt 2 || -z "$2" || "$2" == -- ]]; then
        echo "ERROR: $flag requires an argument." >&2
        exit 1
      fi
      case "$flag" in
        -d|--dir) WORKSPACE_DIR="$(realpath "$2")" ;;
        --runtime) RUNTIME="$2" ;;
        --config-dir) CLAUDE_CONFIG="$(realpath -m "$2")" ;;
        --uid) CONTAINER_UID="$2" ;;
        --gid) CONTAINER_GID="$2" ;;
        --egress-allowlist) EGRESS_ALLOWLIST="$(realpath -m "$2")" ;;
      esac
      shift 2
      ;;
    --no-egress-filter)
      EGRESS_FILTER=0
      shift
      ;;
    *)
      echo "ERROR: Unknown wrapper option: $1 (put Claude arguments after --)." >&2
      exit 1
      ;;
  esac
done

if [[ ! -d "$WORKSPACE_DIR" ]]; then
  echo "ERROR: Workspace directory not found: $WORKSPACE_DIR" >&2
  exit 1
fi
CLAUDE_CONFIG="$(realpath -m "$CLAUDE_CONFIG")"
mkdir -p "$CLAUDE_CONFIG"
if [[ ! -d "$CLAUDE_CONFIG" || ! -w "$CLAUDE_CONFIG" ]]; then
  echo "ERROR: Claude config directory must be writable: $CLAUDE_CONFIG" >&2
  exit 1
fi
if [[ -z "${CLAUDE_MODEL:-}" ]]; then
  echo "ERROR: Set CLAUDE_MODEL to a LiteLLM model alias." >&2
  exit 1
fi
if [[ "$LITE_LLM_BASE_URL" == */v1 || "$LITE_LLM_BASE_URL" == */v1/ || "$LITE_LLM_BASE_URL" == */v1/messages* ]]; then
  echo "ERROR: LITE_LLM_BASE_URL must be the gateway root (Claude appends /v1/messages)." >&2
  exit 1
fi
if [[ ! "$CONTAINER_UID" =~ ^[0-9]+$ || ! "$CONTAINER_GID" =~ ^[0-9]+$ ]]; then
  echo "ERROR: --uid and --gid must be numeric." >&2
  exit 1
fi

NET=""
GATEWAY_CONTAINER=""
cleanup() {
  end_sandbox_session
  if [[ -n "${KEY_TMPFILE:-}" ]]; then
    sudo shred -u "$KEY_TMPFILE" 2>/dev/null || true
    sudo rm -f "$KEY_TMPFILE" 2>/dev/null || true
  fi
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

validate_litellm_params claude
# The file stays mode 0600; match its ownership to the container user rather
# than making the secret readable by other host users.
if [[ "$(stat -c %u:%g "$KEY_TMPFILE")" != "$CONTAINER_UID:$CONTAINER_GID" ]]; then
  sudo chown "$CONTAINER_UID:$CONTAINER_GID" "$KEY_TMPFILE"
fi

volumes=(
  -v "$WORKSPACE_DIR:/workspace"
  -v "$CLAUDE_CONFIG:$CONTAINER_HOME_DIR"
  -v "$KEY_TMPFILE:$KEY_PATH:ro"
)
append_extra_mounts
envs=(
  -e "HOME=$CONTAINER_HOME_DIR"
  -e "CLAUDE_CONFIG_DIR=$CONTAINER_HOME_DIR"
  -e "ANTHROPIC_BASE_URL=$LITE_LLM_BASE_URL"
  -e "ANTHROPIC_MODEL=$CLAUDE_MODEL"
  -e "ANTHROPIC_DEFAULT_HAIKU_MODEL=${CLAUDE_HAIKU_MODEL:-$CLAUDE_MODEL}"
  -e "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1"
  -e "DISABLE_UPDATES=1"
  -e "CLAUDE_CODE_DISABLE_OFFICIAL_MARKETPLACE_AUTOINSTALL=1"
  -e "DISABLE_LOGIN_COMMAND=1"
  -e "DISABLE_LOGOUT_COMMAND=1"
)
if [[ -n "${CLAUDE_SONNET_MODEL:-}" ]]; then
  envs+=(-e "ANTHROPIC_DEFAULT_SONNET_MODEL=$CLAUDE_SONNET_MODEL")
fi
if [[ -n "${CLAUDE_OPUS_MODEL:-}" ]]; then
  envs+=(-e "ANTHROPIC_DEFAULT_OPUS_MODEL=$CLAUDE_OPUS_MODEL")
fi

run_flags=(
  --rm -i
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
if [[ -t 0 && -t 1 ]]; then
  run_flags+=(-t)
fi

# CLI settings take precedence over project/user settings, keeping the mounted
# key helper in effect even when a workspace supplies its own settings.json.
claude_settings="{\"apiKeyHelper\":\"cat $KEY_PATH\"}"
begin_sandbox_session
run_flags+=("${SESSION_LABELS[@]}" --label "$SANDBOX_ROLE_LABEL=sandbox")
if [[ "$EGRESS_FILTER" == "0" ]]; then
  echo -e "\033[1mWARNING: Egress filtering is DISABLED (--no-egress-filter). The container has unrestricted outbound network access.\033[0m" >&2
else
  validate_egress_params
  build_egress_gateway_image
  start_egress_gateway
  run_flags+=(--network "$NET")
  envs+=(
    -e "HTTPS_PROXY=http://$GATEWAY_IP:3128"
    -e "https_proxy=http://$GATEWAY_IP:3128"
    -e "NO_PROXY=localhost,127.0.0.1"
    -e "no_proxy=localhost,127.0.0.1"
    -e "CLAUDE_CODE_PROXY_RESOLVES_HOSTS=1"
  )
fi

status=0
sudo docker run "${run_flags[@]}" "${volumes[@]}" "${envs[@]}" \
  "$IMAGE" --settings "$claude_settings" "${PASSTHROUGH_ARGS[@]}" {SANDBOX_LOCK_FD}>&- || status=$?
exit "$status"
