#!/usr/bin/env bats

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'
load 'test_helper/mocks'
load 'test_helper/env'
load 'test_helper/common_assertions'

# --- Setup / Teardown ---
setup() {
  mock_docker
  mock_sudo

  # isolate HOME so the script's config dir handling never touches the
  # real ~/.config/opencode on the test-running machine
  isolate_home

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
  assert_passes_through_extra_args "$SCRIPT"
}

@test "runs docker with expected image and runtime flags" {
  assert_docker_run_flags "$SCRIPT"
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
  assert_dir_flag_requires_argument "$SCRIPT"
}

@test "mounts custom workspace directory when --dir is provided" {
  assert_custom_workspace_mounted "$SCRIPT"
}

# --- Config directory handling ---
@test "creates opencode config directory if missing" {
  assert_creates_opencode_config_dir "$SCRIPT"
}

@test "warns when opencode.json is missing" {
  assert_warns_when_opencode_json_missing "$SCRIPT"
}

@test "does not warn when opencode.json exists" {
  mkdir -p "$HOME/.config/opencode"
  echo '{}' > "$HOME/.config/opencode/opencode.json"

  run "$SCRIPT"
  assert_success
  refute_output --partial "WARNING: No opencode.json found."
}
