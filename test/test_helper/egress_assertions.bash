#!/usr/bin/env bash
# Shared helpers for egress-gateway-specific behaviors. Some docker calls
# made by lib/egress_filter_setup.sh (e.g. inside opencode.sh's cleanup()
# trap) have their output redirected to /dev/null by the script under test,
# so they never show up in bats' $output. mock_docker additionally logs
# every invocation verbatim to $DOCKER_CALL_LOG, independent of that
# redirection, which is what these helpers assert against.

assert_docker_log_contains() {
  local pattern="$1"
  [[ -f "$DOCKER_CALL_LOG" ]] || fail "docker call log not found: $DOCKER_CALL_LOG"
  grep -qF -- "$pattern" "$DOCKER_CALL_LOG" \
    || fail "expected docker call log to contain: $pattern"$'\n'"--- log ---"$'\n'"$(cat "$DOCKER_CALL_LOG")"
}

refute_docker_log_contains() {
  local pattern="$1"
  [[ -f "$DOCKER_CALL_LOG" ]] || return 0
  if grep -qF -- "$pattern" "$DOCKER_CALL_LOG"; then
    fail "expected docker call log NOT to contain: $pattern"$'\n'"--- log ---"$'\n'"$(cat "$DOCKER_CALL_LOG")"
  fi
}
