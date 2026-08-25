#!/usr/bin/env bash
# Shared environment isolation helpers for bats tests.

# isolate HOME so the script's config dir handling never touches the
# real ~/.config/opencode on the test-running machine
isolate_home() {
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
}

# Clear host-provided environment variables that would otherwise leak into
# the test run (e.g. from a developer's shell or a sourced .env file) and
# make the wrapper's behavior depend on the real host instead of the
# hermetic values the tests set up explicitly. Must be called from each
# test file's setup(), before any test-specific exports.
clear_host_provider_env() {
  unset API_KEY_CMD
  unset OPENCODE_CONFIG
  unset OPENCODE_PROVIDER_TYPE
  unset OPENCODE_CONTAINER_RUNTIME
  unset OPENCODE_WORKSPACE_DIR
  unset OPENCODE_CONTAINER_UID
  unset OPENCODE_CONTAINER_GID
  unset OPENCODE_EGRESS_FILTER
  unset OPENCODE_EGRESS_ALLOWLIST
}

# Creates a minimal opencode.json under $HOME/.config/opencode so that
# tests unrelated to the missing-config warning don't have to see it.
create_default_opencode_config() {
  mkdir -p "$HOME/.config/opencode"
  printf '%s\n' '{}' > "$HOME/.config/opencode/opencode.json"
}
