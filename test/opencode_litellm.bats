#!/usr/bin/env bats

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'
load 'test_helper/mocks/mocks'

# --- Setup / Teardown ---
setup() {
  mock_docker
  mock_sudo

  # isolate HOME so the script's config dir handling never touches the
  # real ~/.config/opencode on the test-running machine
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"

  export LITE_LLM_API_KEY="mock-api-key"
  export LITE_LLM_BASE_URL="mock-llm-base-url"

  SCRIPT="$BATS_TEST_DIRNAME/../opencode_litellm.sh"
}

teardown() {
  unset LITE_LLM_API_KEY
  unset LITE_LLM_BASE_URL
}

# --- Happy path ---
@test "runs litellm version of opencode.sh without params" {
  run "$SCRIPT"
  assert_success
}

@test "passes through extra arguments to the docker command" {
  run "$SCRIPT" foo --bar baz
  assert_success
  assert_output --partial "foo --bar baz"
}

@test "runs docker with expected image and runtime flags" {
  run "$SCRIPT"
  assert_success
  assert_output --partial "--runtime=runsc"
  assert_output --partial "opencode-local"
}

@test "passes LITE_LLM_API_KEY and LITE_LLM_BASE_URL through to the container" {
  run "$SCRIPT"
  assert_success
  assert_output --partial "LITE_LLM_API_KEY=mock-api-key"
  assert_output --partial "LITE_LLM_BASE_URL=mock-llm-base-url"
}

# --- Environment variable validation ---
@test "fails when LITE_LLM_BASE_URL is not set" {
  unset LITE_LLM_BASE_URL
  run "$SCRIPT"
  assert_failure
  assert_output --partial "ERROR: 'LITE_LLM_BASE_URL' is not set."
}

@test "fails when LITE_LLM_API_KEY is not set" {
  unset LITE_LLM_API_KEY
  run "$SCRIPT"
  assert_failure
  assert_output --partial "ERROR: 'LITE_LLM_API_KEY' is not set."
}

# --- --dir / -d argument handling ---
@test "fails when --dir is passed without a path argument" {
  run "$SCRIPT" --dir
  assert_failure
  assert_output --partial "ERROR: --dir requires a path argument."
}

@test "mounts custom workspace directory when --dir is provided" {
  local custom_dir="$BATS_TEST_TMPDIR/custom-workspace"
  mkdir -p "$custom_dir"

  run "$SCRIPT" --dir "$custom_dir"
  assert_success
  assert_output --partial "-v $custom_dir:/workspace"
}

# --- Config directory handling ---
@test "creates opencode config directory if missing" {
  # $HOME/.config/opencode does not exist yet in the isolated test HOME
  run "$SCRIPT"
  assert_success
  assert [ -d "$HOME/.config/opencode" ]
}

@test "warns when opencode.json is missing" {
  run "$SCRIPT"
  assert_success
  assert_output --partial "WARNING: No opencode.json found."
}

@test "does not warn when opencode.json exists" {
  mkdir -p "$HOME/.config/opencode"
  echo '{}' > "$HOME/.config/opencode/opencode.json"

  run "$SCRIPT"
  assert_success
  refute_output --partial "WARNING: No opencode.json found."
}
