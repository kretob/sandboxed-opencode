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

  # isolate HOME so the script's config/credentials handling never touches
  # the real ~/.config on the test-running machine
  isolate_home

  # fake GCP Application Default Credentials file
  ADC_FILE="$HOME/.config/gcloud/application_default_credentials.json"
  mkdir -p "$(dirname "$ADC_FILE")"
  echo '{}' > "$ADC_FILE"

  export GOOGLE_CLOUD_PROJECT="mock-gcp-project"
  export GOOGLE_VERTEX_LOCATION="mock-vertex-location"

  SCRIPT="$BATS_TEST_DIRNAME/../opencode_google_vertex.sh"
}

teardown() {
  unset GOOGLE_CLOUD_PROJECT
  unset GOOGLE_VERTEX_LOCATION
}

# --- Happy path ---
@test "runs google vertex version of opencode.sh without params" {
  run "$SCRIPT"
  assert_success
}

@test "passes through extra arguments to the docker command" {
  assert_passes_through_extra_args "$SCRIPT"
}

@test "runs docker with expected image and runtime flags" {
  assert_docker_run_flags "$SCRIPT"
}

@test "mounts GCP credentials and passes project/location through to the container" {
  run "$SCRIPT"
  assert_success
  assert_output --partial "-v $HOME/.config/gcloud/application_default_credentials.json:/gcp/adc.json:ro"
  assert_output --partial "GOOGLE_CLOUD_PROJECT=mock-gcp-project"
  assert_output --partial "GOOGLE_VERTEX_LOCATION=mock-vertex-location"
}

# --- GCP Application Default Credentials validation ---
@test "fails when GCP Application Default Credentials file is missing" {
  rm -f "$ADC_FILE"
  run "$SCRIPT"
  assert_failure
  assert_output --partial "ERROR: GCP Application Default Credentials not found at:"
}

# --- GOOGLE_CLOUD_PROJECT validation ---
@test "fails when GOOGLE_CLOUD_PROJECT is not set" {
  unset GOOGLE_CLOUD_PROJECT
  run "$SCRIPT"
  assert_failure
  assert_output --partial "ERROR: GOOGLE_CLOUD_PROJECT is not set."
}

# --- GOOGLE_VERTEX_LOCATION resolution ---
@test "uses GOOGLE_VERTEX_LOCATION from env when set" {
  run "$SCRIPT"
  assert_success
  assert_output --partial "GOOGLE_VERTEX_LOCATION=mock-vertex-location"
}

@test "parses location from opencode.json when env var is not set" {
  unset GOOGLE_VERTEX_LOCATION
  mkdir -p "$HOME/.config/opencode"
  echo '{"location": "config-vertex-location"}' > "$HOME/.config/opencode/opencode.json"

  run "$SCRIPT"
  assert_success
  assert_output --partial "GOOGLE_VERTEX_LOCATION=config-vertex-location"
}

@test "fails when GOOGLE_VERTEX_LOCATION is not set and config file does not exist" {
  unset GOOGLE_VERTEX_LOCATION
  run "$SCRIPT"
  assert_failure
  assert_output --partial "but the configuration file does not exist."
}

@test "fails when GOOGLE_VERTEX_LOCATION is not set and config file has no location key" {
  unset GOOGLE_VERTEX_LOCATION
  mkdir -p "$HOME/.config/opencode"
  echo '{}' > "$HOME/.config/opencode/opencode.json"

  run "$SCRIPT"
  assert_failure
  assert_output --partial "but failed to parse a value from the 'location' key."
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
  echo '{"location": "config-vertex-location"}' > "$HOME/.config/opencode/opencode.json"

  run "$SCRIPT"
  assert_success
  refute_output --partial "WARNING: No opencode.json found."
}
