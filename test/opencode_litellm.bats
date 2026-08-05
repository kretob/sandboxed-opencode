#!/usr/bin/env bats

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'
load 'test_helper/mocks'
load 'test_helper/env'
load 'test_helper/common_assertions'
load 'test_helper/litellm_assertions'

# --- Setup / Teardown ---
setup() {
  mock_docker
  mock_sudo

  isolate_home

  export LITE_LLM_BASE_URL="mock-llm-base-url"

  SCRIPT="$BATS_TEST_DIRNAME/../opencode_litellm.sh"
}

teardown() {
  unset LITE_LLM_BASE_URL
}

# --- Happy path ---
@test "runs litellm version of opencode.sh without params" {
  export LITE_LLM_API_KEY="mock-api-key"
  run "$SCRIPT"
  assert_success
  unset LITE_LLM_API_KEY
}

@test "passes through extra arguments to the docker command" {
  export LITE_LLM_API_KEY="mock-api-key"
  assert_passes_through_extra_args "$SCRIPT"
  unset LITE_LLM_API_KEY
}

@test "runs docker with expected image and runtime flags" {
  export LITE_LLM_API_KEY="mock-api-key"
  assert_docker_run_flags "$SCRIPT"
  unset LITE_LLM_API_KEY
}

@test "uses custom runtime when OPENCODE_CONTAINER_RUNTIME is set" {
  export LITE_LLM_API_KEY="mock-api-key"
  assert_uses_custom_container_runtime "$SCRIPT"
  unset LITE_LLM_API_KEY
}

@test "passes LITE_LLM_BASE_URL through to the container" {
  export LITE_LLM_API_KEY="mock-api-key"
  run "$SCRIPT"
  assert_success
  assert_output --partial "LITE_LLM_BASE_URL=mock-llm-base-url"
  unset LITE_LLM_API_KEY
}

# --- API key injection (secrets-file mechanism) ---
@test "does not pass LITE_LLM_API_KEY through as a docker -e flag" {
  export LITE_LLM_API_KEY="mock-api-key"
  run "$SCRIPT"
  assert_success
  refute_output --partial "LITE_LLM_API_KEY=mock-api-key"
  unset LITE_LLM_API_KEY
}

@test "mounts the generated secrets file read-only into the container" {
  export LITE_LLM_API_KEY="mock-api-key"
  run "$SCRIPT"
  assert_success
  assert_output --partial ":/home/opencodeuser/.secrets/litellm-key:ro"
  unset LITE_LLM_API_KEY
}

@test "writes the LITE_LLM_API_KEY value into the mounted secrets file" {
  export LITE_LLM_API_KEY="mock-api-key"
  run "$SCRIPT"
  assert_success
  keyfile="$(get_secrets_keyfile)"
  assert_equal "$(cat "$keyfile")" "mock-api-key"
  unset LITE_LLM_API_KEY
}

@test "restricts the secrets file permissions to 600" {
  export LITE_LLM_API_KEY="mock-api-key"
  run "$SCRIPT"
  assert_success
  keyfile="$(get_secrets_keyfile)"
  assert_equal "$(stat -c '%a' "$keyfile")" "600"
  unset LITE_LLM_API_KEY
}

@test "uses API_KEY_CMD output instead of LITE_LLM_API_KEY when both are set" {
  export LITE_LLM_API_KEY="mock-api-key"
  export API_KEY_CMD='printf %s cmd-provided-key'

  run "$SCRIPT"
  assert_success
  keyfile="$(get_secrets_keyfile)"
  assert_equal "$(cat "$keyfile")" "cmd-provided-key"

  unset API_KEY_CMD
  unset LITE_LLM_API_KEY
}

@test "does not leak the API_KEY_CMD-provided key via a docker -e flag" {
  export API_KEY_CMD='printf %s cmd-provided-key'

  run "$SCRIPT"
  assert_success
  refute_output --partial "cmd-provided-key"

  unset API_KEY_CMD
}

# --- Environment variable validation ---
@test "fails when LITE_LLM_BASE_URL is not set" {
  unset LITE_LLM_BASE_URL
  run "$SCRIPT"
  assert_failure
  assert_output --partial "ERROR: 'LITE_LLM_BASE_URL' is not set."
}

@test "fails when LITE_LLM_API_KEY is not set" {
  run "$SCRIPT"
  assert_failure
  assert_output --partial "ERROR: Set ENV 'LITE_LLM_API_KEY' or 'API_KEY_CMD' to inject api-key"
}

# --- --dir / -d argument handling ---
@test "fails when --dir is passed without a path argument" {
  assert_dir_flag_requires_argument "$SCRIPT"
}

@test "mounts custom workspace directory when --dir is provided" {
  export LITE_LLM_API_KEY="mock-api-key"
  assert_custom_workspace_mounted "$SCRIPT"
  unset LITE_LLM_API_KEY
}

# --- Config directory handling ---
@test "creates opencode config directory if missing" {
  export LITE_LLM_API_KEY="mock-api-key"
  assert_creates_opencode_config_dir "$SCRIPT"
  unset LITE_LLM_API_KEY
}

@test "warns when opencode.json is missing" {
  export LITE_LLM_API_KEY="mock-api-key"
  assert_warns_when_opencode_json_missing "$SCRIPT"
  unset LITE_LLM_API_KEY
}

@test "does not warn when opencode.json exists" {
  export LITE_LLM_API_KEY="mock-api-key"
  mkdir -p "$HOME/.config/opencode"
  echo '{}' > "$HOME/.config/opencode/opencode.json"

  run "$SCRIPT"
  assert_success
  refute_output --partial "WARNING: No opencode.json found."
  unset LITE_LLM_API_KEY
}
