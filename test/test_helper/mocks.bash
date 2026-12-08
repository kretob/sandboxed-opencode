#!/usr/bin/env bash
# Shared mock helpers for stubbing external commands in bats tests.

mock_docker() {
  mkdir -p "$BATS_FILE_TMPDIR/bin"
  cat > "$BATS_FILE_TMPDIR/bin/docker" <<'INNER_EOF'
#!/usr/bin/env bash
# Logs every invocation verbatim (independent of the caller's own stdout
# redirection) so tests can assert on calls whose output the script under
# test discards, e.g. cleanup()'s `docker rm -f` / `docker network rm`, or
# the >/dev/null'd `docker network create` / gateway `docker run -d`.
if [[ -n "${DOCKER_CALL_LOG:-}" ]]; then
  printf '%s\n' "$*" >> "$DOCKER_CALL_LOG"
fi

# ── Special-cased subcommands used by lib/egress_filter_setup.sh ─────────────
if [[ "$1" == container && "$2" == ls && "$*" == *"--filter id="* ]]; then
  id=${@: -1}
  id=${id#id=}
  for absent_id in ${MOCK_CONTAINER_ABSENT_IDS:-}; do
    [[ $absent_id == "$id" ]] && exit 0
  done
  printf '%s' "$id"
  exit 0
fi
case "$1 $2" in
  "container ls"|"network ls")
    case "$*" in
      *io.sandboxed-code.role=sandbox) printf '%s' "${MOCK_SANDBOX_IDS:-}" ;;
      *io.sandboxed-code.role=proxy) printf '%s' "${MOCK_PROXY_IDS:-}" ;;
      *io.sandboxed-code.role=network) printf '%s' "${MOCK_NETWORK_IDS:-}" ;;
      *--format*) printf '%s' "${MOCK_SESSION_IDS:-}" ;;
      'network ls '*) printf '%s' "${MOCK_DISCOVERY_NETWORK_IDS:-}" ;;
    esac
    exit 0
    ;;
  "container inspect")
    case "${@: -1}" in
      "${MOCK_SANDBOX_IDS:-}")
        inspect_status=${MOCK_SANDBOX_INSPECT_STATUS:-0}
        inspect_error=${MOCK_SANDBOX_INSPECT_ERROR:-No such container}
        inspect_state=${MOCK_SANDBOX_STATE:-exited}
        ;;
      "${MOCK_PROXY_IDS:-}")
        inspect_status=${MOCK_PROXY_INSPECT_STATUS:-0}
        inspect_error=${MOCK_PROXY_INSPECT_ERROR:-No such container}
        inspect_state=${MOCK_PROXY_STATE:-exited}
        ;;
      *) inspect_status=0; inspect_state=exited ;;
    esac
    if [[ $inspect_status != 0 ]]; then
      printf '%s\n' "$inspect_error" >&2
      exit "$inspect_status"
    fi
    [[ $inspect_state != error ]] || exit 1
    printf '%s\n' "$inspect_state"
    exit 0
    ;;
  "network rm")
    if [[ "${MOCK_NETWORK_RM_STATUS:-0}" != 0 ]]; then
      printf '%s\n' "${MOCK_NETWORK_RM_ERROR:-network has attached containers}" >&2
    fi
    exit "${MOCK_NETWORK_RM_STATUS:-0}"
    ;;
  "rm "*)
    container_id=${@: -1}
    rm_status=0
    for failed_id in ${MOCK_CONTAINER_RM_FAIL_IDS:-}; do
      [[ $failed_id == "$container_id" ]] && rm_status=${MOCK_CONTAINER_RM_STATUS:-1}
    done
    if [[ $rm_status != 0 ]]; then
      printf '%s\n' "${MOCK_CONTAINER_RM_ERROR:-No such container}" >&2
    fi
    exit "$rm_status"
    ;;
  "network inspect")
    printf '%s\n' "${MOCK_NETWORK_SESSION:-}"
    exit 0
    ;;
  "image inspect")
    # build_egress_gateway_image: controls whether a `docker build` is triggered.
    [[ "${MOCK_DOCKER_IMAGE_EXISTS:-1}" == "1" ]] && exit 0 || exit 1
    ;;
  "inspect -f")
    # start_egress_gateway: captured into GATEWAY_IP.
    echo "${MOCK_GATEWAY_IP:-172.30.0.5}"
    exit 0
    ;;
esac

if [[ "$1" == "logs" ]]; then
  # start_egress_gateway's readiness poll greps this for the ready string.
  if [[ "${MOCK_DOCKER_GATEWAY_READY:-1}" == "1" ]]; then
    echo "2024/01/01 00:00:00| Accepting HTTP Socket connections"
  fi
  exit 0
fi

if [[ "$1" == "run" && -n "${MOCK_KEY_CAPTURE:-}" ]]; then
  for arg in "$@"; do
    if [[ "$arg" == *:/home/opencodeuser/.secrets/litellm-key:ro ]]; then
      key_file="${arg%%:/home/opencodeuser/.secrets/litellm-key:ro}"
      printf '%s %s %s\n' "$key_file" "$(wc -c < "$key_file")" "$(stat -c %a "$key_file")" > "$MOCK_KEY_CAPTURE"
    fi
  done
fi

echo "docker called with: $@"
exit 0
INNER_EOF
  chmod +x "$BATS_FILE_TMPDIR/bin/docker"
  export PATH="$BATS_FILE_TMPDIR/bin:$PATH"
}

mock_sudo() {
  # Pass-through mock: just exec the command that was passed to sudo,
  # ignoring any sudo-specific flags (-n, -E, -u, etc.) since real
  # privilege escalation isn't needed/available in tests.
  mkdir -p "$BATS_FILE_TMPDIR/bin"
  cat > "$BATS_FILE_TMPDIR/bin/sudo" <<'INNER_EOF'
#!/usr/bin/env bash
exec "$@"
INNER_EOF
  chmod +x "$BATS_FILE_TMPDIR/bin/sudo"
  export PATH="$BATS_FILE_TMPDIR/bin:$PATH"
}
