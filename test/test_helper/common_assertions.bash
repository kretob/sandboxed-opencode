#!/usr/bin/env bash
# Shared assertions for behaviors common to all opencode_*.sh wrapper
# scripts (docker/dir/config-dir handling). Each function runs the given
# script and asserts on its output; the calling @test still provides the
# test name/description shown in failure output.

# --- Docker invocation / passthrough args ---
assert_passes_through_extra_args() {
  local script="$1"
  run "$script" foo --bar baz
  assert_success
  assert_output --partial "foo --bar baz"
}

assert_docker_run_flags() {
  local script="$1"
  run "$script"
  assert_success
  assert_output --partial "--runtime=runsc"
  assert_output --partial "opencode-local"
}

assert_uses_custom_container_runtime() {
  local script="$1"
  export OPENCODE_CONTAINER_RUNTIME="kata"

  run "$script"
  assert_success
  assert_output --partial "--runtime=kata"

  unset OPENCODE_CONTAINER_RUNTIME
}

# --- --dir / -d argument handling ---
assert_dir_flag_requires_argument() {
  local script="$1"
  run "$script" --dir
  assert_failure
  assert_output --partial "ERROR: --dir requires a path argument."
}

assert_custom_workspace_mounted() {
  local script="$1"
  local custom_dir="$BATS_TEST_TMPDIR/custom-workspace"
  mkdir -p "$custom_dir"

  run "$script" --dir "$custom_dir"
  assert_success
  assert_output --partial "-v $custom_dir:/workspace"
}

# --- Config directory handling ---
assert_creates_opencode_config_dir() {
  local script="$1"
  # $HOME/.config/opencode is expected to not exist yet in the isolated test HOME
  run "$script"
  assert_success
  assert [ -d "$HOME/.config/opencode" ]
}

assert_warns_when_opencode_json_missing() {
  local script="$1"
  run "$script"
  assert_success
  assert_output --partial "WARNING: No opencode.json found."
}
