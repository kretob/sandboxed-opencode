#!/usr/bin/env bats

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'
load 'test_helper/mocks'
load 'test_helper/env'
load 'test_helper/common_assertions'
load 'test_helper/litellm_assertions'

setup() {
  mock_docker
  mock_sudo
  isolate_home
  clear_host_provider_env

  export LITE_LLM_BASE_URL="mock-llm-base-url"
  export LITE_LLM_API_KEY="mock-api-key"
  export GOOGLE_CLOUD_PROJECT="mock-gcp-project"
  export GOOGLE_VERTEX_LOCATION="mock-vertex-location"

  ADC_FILE="$HOME/.config/gcloud/application_default_credentials.json"
  mkdir -p "$(dirname "$ADC_FILE")"
  printf '%s\n' '{}' > "$ADC_FILE"
  export GCP_ADC="$ADC_FILE"

  create_default_opencode_config

  SCRIPT="$BATS_TEST_DIRNAME/../opencode.sh"
}

teardown() {
  unset LITE_LLM_BASE_URL LITE_LLM_API_KEY API_KEY_CMD
  unset GOOGLE_CLOUD_PROJECT GOOGLE_VERTEX_LOCATION GCP_ADC
  unset OPENCODE_CONTAINER_RUNTIME OPENCODE_PROVIDER_TYPE OPENCODE_WORKSPACE_DIR
  unset OPENCODE_CONFIG OPENCODE_CONTAINER_UID OPENCODE_CONTAINER_GID
}

@test "runs the default litellm provider" {
  run "$SCRIPT"
  assert_success
  assert_output --partial "LITE_LLM_BASE_URL=mock-llm-base-url"
  assert_output --partial ":/home/opencodeuser/.secrets/litellm-key:ro"
}

@test "runs correctly through a symlink" {
  local symlink="$BATS_TEST_TMPDIR/opencode"
  ln -s "$SCRIPT" "$symlink"
  run "$symlink"
  assert_success
  assert_output --partial "opencode-local"
}

@test "selects the gcp provider with --provider" {
  run "$SCRIPT" --provider gcp
  assert_success
  assert_output --partial "/gcp/adc.json:ro"
  assert_output --partial "GOOGLE_CLOUD_PROJECT=mock-gcp-project"
  assert_output --partial "GOOGLE_VERTEX_LOCATION=mock-vertex-location"
  refute_output --partial "litellm-key"
}

@test "selects the provider from OPENCODE_PROVIDER_TYPE" {
  export OPENCODE_PROVIDER_TYPE=gcp
  run "$SCRIPT"
  assert_success
  assert_output --partial "/gcp/adc.json:ro"
}

@test "script provider flag overrides the provider environment variable" {
  export OPENCODE_PROVIDER_TYPE=gcp
  run "$SCRIPT" --provider litellm
  assert_success
  assert_output --partial "litellm-key"
  refute_output --partial "/gcp/adc.json"
}

@test "rejects an invalid provider" {
  run "$SCRIPT" --provider invalid
  assert_failure
  assert_output --partial "ERROR: --provider must be one of: litellm, gcp."
}

@test "passes through extra arguments to the docker command" {
  assert_passes_through_extra_args "$SCRIPT"
}

@test "runs docker with expected image and runtime flags" {
  assert_docker_run_flags "$SCRIPT"
}

@test "uses custom runtime from the environment" {
  assert_uses_custom_container_runtime "$SCRIPT"
}

@test "script runtime flag overrides the runtime environment variable" {
  export OPENCODE_CONTAINER_RUNTIME=env-runtime
  run "$SCRIPT" --runtime flag-runtime
  assert_success
  assert_output --partial "--runtime=flag-runtime"
  refute_output --partial "--runtime=env-runtime"
}

@test "passes custom uid and gid to docker" {
  run "$SCRIPT" --uid 1234 --gid 2345
  assert_success
  assert_output --partial "--user 1234:2345"
}

@test "uses OPENCODE_WORKSPACE_DIR by default" {
  local workspace="$BATS_TEST_TMPDIR/environment-workspace"
  mkdir -p "$workspace"
  export OPENCODE_WORKSPACE_DIR="$workspace"
  run "$SCRIPT"
  assert_success
  assert_output --partial "-v $workspace:/workspace"
}

@test "--dir overrides OPENCODE_WORKSPACE_DIR" {
  local workspace="$BATS_TEST_TMPDIR/flag-workspace"
  mkdir -p "$workspace"
  export OPENCODE_WORKSPACE_DIR="$BATS_TEST_TMPDIR/environment-workspace"
  run "$SCRIPT" --dir "$workspace"
  assert_success
  assert_output --partial "-v $workspace:/workspace"
}

@test "fails when --dir is passed without a path argument" {
  assert_dir_flag_requires_argument "$SCRIPT"
}

@test "creates the configured opencode directory and warns about a missing config" {
  local config_dir="$BATS_TEST_TMPDIR/custom-config"
  run "$SCRIPT" --config-dir "$config_dir"
  assert_success
  assert [ -d "$config_dir" ]
  assert_output --partial "WARNING: No opencode.json found."
}

@test "does not warn when opencode.json exists" {
  run "$SCRIPT"
  assert_success
  refute_output --partial "WARNING: No opencode.json found."
}

@test "fails when the litellm base URL is not set" {
  unset LITE_LLM_BASE_URL
  run "$SCRIPT"
  assert_failure
  assert_output --partial "ERROR: 'LITE_LLM_BASE_URL' is not set."
}

@test "fails when the litellm API key is not set" {
  unset LITE_LLM_API_KEY API_KEY_CMD
  run "$SCRIPT"
  assert_failure
  assert_output --partial "ERROR: Set ENV 'LITE_LLM_API_KEY' or 'API_KEY_CMD' to inject api-key"
}

@test "an inherited API_KEY_CMD is cleared by the test environment" {
  # clear_host_provider_env (called from setup) must have unset any
  # host-inherited API_KEY_CMD, so LITE_LLM_API_KEY alone determines the key.
  run bash -c '[[ -z "${API_KEY_CMD:-}" ]]'
  assert_success
}

@test "uses LITE_LLM_API_KEY successfully when API_KEY_CMD is unset" {
  unset API_KEY_CMD
  run "$SCRIPT"
  assert_success
  assert_output --partial ":/home/opencodeuser/.secrets/litellm-key:ro"
}

@test "uses a mocked API_KEY_CMD successfully" {
  export API_KEY_CMD='printf %s cmd-provided-key'
  run "$SCRIPT"
  assert_success
  assert_output --partial ":/home/opencodeuser/.secrets/litellm-key:ro"
  refute_output --partial "cmd-provided-key"
}

@test "fails when API_KEY_CMD exits with a non-zero status" {
  export API_KEY_CMD="$BATS_TEST_TMPDIR/failing-key-cmd.sh"
  printf '%s\n' '#!/usr/bin/env bash' 'exit 1' > "$API_KEY_CMD"
  chmod +x "$API_KEY_CMD"
  run "$SCRIPT"
  assert_failure
}

@test "succeeds when API_KEY_CMD produces empty output (no content validation)" {
  export API_KEY_CMD='printf %s ""'
  run "$SCRIPT"
  assert_success
  assert_output --partial ":/home/opencodeuser/.secrets/litellm-key:ro"
}

@test "API_KEY_CMD takes precedence over LITE_LLM_API_KEY when both are set" {
  export API_KEY_CMD='printf %s cmd-provided-key'
  export LITE_LLM_API_KEY="mock-api-key"
  run "$SCRIPT"
  assert_success
  refute_output --partial "cmd-provided-key"
  refute_output --partial "mock-api-key"
  assert_output --partial ":/home/opencodeuser/.secrets/litellm-key:ro"
}

@test "does not pass the litellm API key as a docker environment variable" {
  run "$SCRIPT"
  assert_success
  refute_output --partial "LITE_LLM_API_KEY=mock-api-key"
}

@test "fails when GCP credentials are missing" {
  rm -f "$ADC_FILE"
  run "$SCRIPT" --provider gcp
  assert_failure
  assert_output --partial "ERROR: GCP Application Default Credentials not found at:"
}

@test "fails when GOOGLE_CLOUD_PROJECT is not set" {
  unset GOOGLE_CLOUD_PROJECT
  run "$SCRIPT" --provider gcp
  assert_failure
  assert_output --partial "ERROR: GOOGLE_CLOUD_PROJECT is not set."
}

@test "reads GOOGLE_VERTEX_LOCATION from opencode.json for gcp" {
  unset GOOGLE_VERTEX_LOCATION
  mkdir -p "$HOME/.config/opencode"
  printf '%s\n' '{"location": "config-vertex-location"}' > "$HOME/.config/opencode/opencode.json"
  run "$SCRIPT" --provider gcp
  assert_success
  assert_output --partial "GOOGLE_VERTEX_LOCATION=config-vertex-location"
}

@test "fails when gcp location is absent from the environment and config" {
  unset GOOGLE_VERTEX_LOCATION
  rm -f "$HOME/.config/opencode/opencode.json"
  run "$SCRIPT" --provider gcp
  assert_failure
  assert_output --partial "but the configuration file does not exist."
}
