#!/usr/bin/env bash
# Shared assertions for behaviors covered by opencode.bats. Each function
# runs the given script and asserts on its output; the calling @test still
# provides the test name/description shown in failure output.

# --- Docker invocation ---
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

# --- Argument handling ---
assert_dir_flag_requires_argument() {
  local script="$1"
  run "$script" --dir
  assert_failure
  assert_output --partial "ERROR: --dir requires a path argument."
}
