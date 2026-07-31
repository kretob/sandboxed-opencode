#!/usr/bin/env bats

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'
load 'test_helper/mocks/mocks'

# --- Setup / Teardown ---
setup() {
  mock_docker
  mock_sudo

  # isolate HOME so the script's config/credentials handling never touches
  # the real ~/.config on the test-running machine
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"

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
  echo '{"location": "config-vertex-location"}' > "$HOME/.config/opencode/opencode.json"

  run "$SCRIPT"
  assert_success
  refute_output --partial "WARNING: No opencode.json found."
}
