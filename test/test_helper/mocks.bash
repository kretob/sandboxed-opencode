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
if [[ "$2" == inspect && "$*" == *io.sandboxed-code.managed* ]]; then
  session=$(sed -n 's/.*--filter label=io\.sandboxed-code\.session=\([^ ]*\).*/\1/p' "$DOCKER_CALL_LOG" | tail -1)
  case "${@: -1}" in
    "$MOCK_SANDBOX_IDS") role=sandbox ;;
    "$MOCK_PROXY_IDS") role=proxy ;;
    "$MOCK_NETWORK_IDS") role=network ;;
  esac
  printf '1 %s %s\n' "$session" "$role"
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
    [[ ${MOCK_SANDBOX_STATE:-exited} != error ]] || exit 1
    printf '%s\n' "${MOCK_SANDBOX_STATE:-exited}"
    exit 0
    ;;
  "network rm")
    exit "${MOCK_NETWORK_RM_STATUS:-0}"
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
