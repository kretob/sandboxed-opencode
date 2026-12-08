#!/usr/bin/env bats
# Tests for session cleanup and the egress-allowlist gateway feature
# (lib/session_cleanup.sh, lib/egress_filter_setup.sh,
# plus the related flag/env parsing in lib/param_parsing.sh and the
# gateway wiring in opencode.sh). All docker/sudo calls are mocked; no real
# containers, images, or networks are created — see test_helper/mocks.bash.

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'
load 'test_helper/mocks'
load 'test_helper/env'
load 'test_helper/egress_assertions'

setup() {
  mock_docker
  mock_sudo
  isolate_home
  clear_host_provider_env

  export LITE_LLM_BASE_URL="mock-llm-base-url"
  export LITE_LLM_API_KEY="mock-api-key"

  create_default_opencode_config

  DOCKER_CALL_LOG="$BATS_TEST_TMPDIR/docker-calls.log"
  export DOCKER_CALL_LOG

  SCRIPT="$BATS_TEST_DIRNAME/../opencode.sh"
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
}

teardown() {
  unset LITE_LLM_BASE_URL LITE_LLM_API_KEY
  unset OPENCODE_EGRESS_FILTER OPENCODE_EGRESS_ALLOWLIST
  unset MOCK_DOCKER_IMAGE_EXISTS MOCK_DOCKER_GATEWAY_READY MOCK_GATEWAY_IP
}

# --- Default (egress filtering on) ---

@test "starts the egress gateway network and container by default" {
  run "$SCRIPT"
  assert_success
  assert_docker_log_contains "network create --internal --label io.sandboxed-code.managed=1"
  assert_docker_log_contains "run -d --rm --name opencode-egress-gw-"
  assert_output --partial "network connect opencode-egress-net-"
}

@test "gateway container is run with a hardened security profile" {
  run "$SCRIPT"
  assert_success
  assert_docker_log_contains "--cap-drop=ALL --security-opt=no-new-privileges"
}

@test "mounts the default allowlist read-only into the gateway container" {
  run "$SCRIPT"
  assert_success
  assert_docker_log_contains "$REPO_ROOT/egress/allowlist.conf:/etc/opencode/allowlist.conf:ro"
}

@test "connects the main container to the internal egress network" {
  run "$SCRIPT"
  assert_success
  assert_output --partial "--network opencode-egress-net-"
}

@test "injects HTTPS_PROXY and NO_PROXY pointing at the gateway" {
  export MOCK_GATEWAY_IP="172.99.0.7"
  run "$SCRIPT"
  assert_success
  assert_output --partial "-e HTTPS_PROXY=http://172.99.0.7:3128"
  assert_output --partial "-e https_proxy=http://172.99.0.7:3128"
  assert_output --partial "-e NO_PROXY=localhost,127.0.0.1"
  assert_output --partial "-e no_proxy=localhost,127.0.0.1"
}

@test "does not build the gateway image when it already exists" {
  export MOCK_DOCKER_IMAGE_EXISTS=1
  run "$SCRIPT"
  assert_success
  refute_docker_log_contains "build -t opencode-egress-gw"
}

@test "builds the gateway image when it is missing" {
  export MOCK_DOCKER_IMAGE_EXISTS=0
  run "$SCRIPT"
  assert_success
  assert_docker_log_contains "build -t opencode-egress-gw $REPO_ROOT/egress/gateway"
}

# --- Cleanup ---

@test "removes labeled orphan resources on startup even with filtering disabled" {
  export MOCK_SESSION_IDS=11111111-1111-4111-8111-111111111111
  printf -v MOCK_PROXY_IDS '%064d' 2
  printf -v MOCK_NETWORK_IDS '%064d' 3
  export MOCK_PROXY_IDS MOCK_NETWORK_IDS
  run "$SCRIPT" --no-egress-filter
  assert_success
  assert_docker_log_contains "rm -f $MOCK_PROXY_IDS"
  assert_docker_log_contains "network rm $MOCK_NETWORK_IDS"
}

@test "startup sweep skips a session whose launcher holds the lock" {
  export MOCK_SESSION_IDS=11111111-1111-4111-8111-111111111111
  mkdir -m 700 "$HOME/.sandboxed-code-locks"
  exec 8>"$HOME/.sandboxed-code-locks/$MOCK_SESSION_IDS.lock"
  flock -n 8
  run "$SCRIPT" --no-egress-filter 8>&-
  exec 8>&-
  assert_success
  refute_docker_log_contains "label=io.sandboxed-code.session=$MOCK_SESSION_IDS"
}

@test "startup sweep discovers a network left before the proxy was created" {
  export MOCK_NETWORK_SESSION=11111111-1111-4111-8111-111111111111
  printf -v MOCK_NETWORK_IDS '%064d' 3
  export MOCK_NETWORK_IDS MOCK_DISCOVERY_NETWORK_IDS="$MOCK_NETWORK_IDS"
  source "$REPO_ROOT/lib/session_cleanup.sh"
  run begin_sandbox_session
  assert_success
  assert_docker_log_contains "network rm $MOCK_NETWORK_IDS"
}

@test "startup sweep leaves a live sandbox session alone" {
  export MOCK_SESSION_IDS=11111111-1111-4111-8111-111111111111 MOCK_SANDBOX_STATE=running
  printf -v MOCK_SANDBOX_IDS '%064d' 1
  export MOCK_SANDBOX_IDS
  source "$REPO_ROOT/lib/session_cleanup.sh"
  run begin_sandbox_session
  assert_output --partial "sandbox $MOCK_SANDBOX_IDS is not stopped (running)"
  assert_docker_log_contains "container inspect --format {{.State.Status}} $MOCK_SANDBOX_IDS"
  refute_docker_log_contains "rm $MOCK_SANDBOX_IDS"
}

@test "startup sweep retains proxy and network when sandbox inspection fails and it may remain" {
  export MOCK_SESSION_IDS=11111111-1111-4111-8111-111111111111 MOCK_SANDBOX_INSPECT_STATUS=1
  printf -v MOCK_SANDBOX_IDS '%064d' 1
  printf -v MOCK_PROXY_IDS '%064d' 2
  printf -v MOCK_NETWORK_IDS '%064d' 3
  export MOCK_SANDBOX_IDS MOCK_PROXY_IDS MOCK_NETWORK_IDS
  source "$REPO_ROOT/lib/session_cleanup.sh"
  run begin_sandbox_session
  assert_output --partial 'it may still exist, leaving its gateway and network'
  refute_docker_log_contains "rm $MOCK_SANDBOX_IDS"
  refute_docker_log_contains "rm -f $MOCK_PROXY_IDS"
  refute_docker_log_contains "network rm $MOCK_NETWORK_IDS"
}

@test "startup sweep continues cleanup after an auto-removed sandbox disappears" {
  export MOCK_SESSION_IDS=11111111-1111-4111-8111-111111111111 MOCK_SANDBOX_INSPECT_STATUS=1
  printf -v MOCK_SANDBOX_IDS '%064d' 1
  printf -v MOCK_PROXY_IDS '%064d' 2
  printf -v MOCK_NETWORK_IDS '%064d' 3
  export MOCK_SANDBOX_IDS MOCK_PROXY_IDS MOCK_NETWORK_IDS MOCK_CONTAINER_ABSENT_IDS="$MOCK_SANDBOX_IDS"
  source "$REPO_ROOT/lib/session_cleanup.sh"
  run begin_sandbox_session
  assert_docker_log_contains "rm -f $MOCK_PROXY_IDS"
  assert_docker_log_contains "network rm $MOCK_NETWORK_IDS"
}

@test "startup sweep continues cleanup when the sandbox vanishes during removal" {
  export MOCK_SESSION_IDS=11111111-1111-4111-8111-111111111111 MOCK_CONTAINER_RM_STATUS=1
  printf -v MOCK_SANDBOX_IDS '%064d' 1
  printf -v MOCK_PROXY_IDS '%064d' 2
  printf -v MOCK_NETWORK_IDS '%064d' 3
  export MOCK_SANDBOX_IDS MOCK_PROXY_IDS MOCK_NETWORK_IDS MOCK_CONTAINER_ABSENT_IDS="$MOCK_SANDBOX_IDS" MOCK_CONTAINER_RM_FAIL_IDS="$MOCK_SANDBOX_IDS"
  source "$REPO_ROOT/lib/session_cleanup.sh"
  run begin_sandbox_session
  assert_docker_log_contains "rm -f $MOCK_PROXY_IDS"
  assert_docker_log_contains "network rm $MOCK_NETWORK_IDS"
}

@test "startup sweep retains a network when proxy removal fails and the proxy remains" {
  export MOCK_SESSION_IDS=11111111-1111-4111-8111-111111111111 MOCK_CONTAINER_RM_STATUS=1
  printf -v MOCK_PROXY_IDS '%064d' 2
  printf -v MOCK_NETWORK_IDS '%064d' 3
  export MOCK_PROXY_IDS MOCK_NETWORK_IDS MOCK_CONTAINER_RM_FAIL_IDS="$MOCK_PROXY_IDS"
  source "$REPO_ROOT/lib/session_cleanup.sh"
  run begin_sandbox_session
  assert_output --partial "could not remove proxy $MOCK_PROXY_IDS; it may still exist, leaving its network"
  refute_docker_log_contains "network rm $MOCK_NETWORK_IDS"
}

@test "network removal failure is reported without disconnecting endpoints" {
  export MOCK_SESSION_IDS=11111111-1111-4111-8111-111111111111 MOCK_NETWORK_RM_STATUS=1 MOCK_NETWORK_RM_ERROR='network endpoint remains attached'
  printf -v MOCK_NETWORK_IDS '%064d' 3
  export MOCK_NETWORK_IDS
  source "$REPO_ROOT/lib/session_cleanup.sh"
  run begin_sandbox_session
  assert_output --partial "could not remove network $MOCK_NETWORK_IDS after 3 attempts: network endpoint remains attached"
  assert_docker_log_contains "network rm $MOCK_NETWORK_IDS"
  refute_docker_log_contains 'network disconnect'
}

@test "exit cleanup force-removes the current sandbox" {
  export MOCK_SANDBOX_IDS MOCK_PROXY_IDS MOCK_NETWORK_IDS
  printf -v MOCK_SANDBOX_IDS '%064d' 1
  printf -v MOCK_PROXY_IDS '%064d' 2
  printf -v MOCK_NETWORK_IDS '%064d' 3
  source "$REPO_ROOT/lib/session_cleanup.sh"
  run remove_session_resources 11111111-1111-4111-8111-111111111111 exit
  assert_docker_log_contains "rm -f $MOCK_SANDBOX_IDS"
}

@test "sweep mode refuses to force-remove a sandbox" {
  export MOCK_SANDBOX_IDS MOCK_PROXY_IDS MOCK_NETWORK_IDS
  printf -v MOCK_SANDBOX_IDS '%064d' 1
  printf -v MOCK_PROXY_IDS '%064d' 2
  printf -v MOCK_NETWORK_IDS '%064d' 3
  source "$REPO_ROOT/lib/session_cleanup.sh"
  run remove_session_resources 11111111-1111-4111-8111-111111111111 sweep
  assert_docker_log_contains "rm $MOCK_SANDBOX_IDS"
  refute_docker_log_contains "rm -f $MOCK_SANDBOX_IDS"
}

# --- --no-egress-filter / OPENCODE_EGRESS_FILTER=0 ---

@test "--no-egress-filter warns and disables the gateway" {
  run "$SCRIPT" --no-egress-filter
  assert_success
  assert_output --partial "WARNING: Egress filtering is DISABLED"
}

@test "--no-egress-filter runs without the gateway network or proxy env" {
  run "$SCRIPT" --no-egress-filter
  assert_success
  refute_output --partial "--network opencode-egress-net-"
  refute_output --partial "HTTPS_PROXY"
  refute_docker_log_contains "network create --internal"
  refute_docker_log_contains "run -d --rm --name opencode-egress-gw-"
}

@test "OPENCODE_EGRESS_FILTER=0 disables the gateway like the flag" {
  export OPENCODE_EGRESS_FILTER=0
  run "$SCRIPT"
  assert_success
  assert_output --partial "WARNING: Egress filtering is DISABLED"
  refute_output --partial "--network opencode-egress-net-"
}

@test "--no-egress-filter flag overrides OPENCODE_EGRESS_FILTER=1" {
  export OPENCODE_EGRESS_FILTER=1
  run "$SCRIPT" --no-egress-filter
  assert_success
  assert_output --partial "WARNING: Egress filtering is DISABLED"
}

# --- --egress-allowlist / OPENCODE_EGRESS_ALLOWLIST ---

@test "--egress-allowlist overrides the default allowlist path" {
  local custom="$BATS_TEST_TMPDIR/custom-allowlist.conf"
  printf '%s\n' "example.com" > "$custom"
  run "$SCRIPT" --egress-allowlist "$custom"
  assert_success
  assert_docker_log_contains "$custom:/etc/opencode/allowlist.conf:ro"
}

@test "OPENCODE_EGRESS_ALLOWLIST sets the allowlist path via the environment" {
  local custom="$BATS_TEST_TMPDIR/env-allowlist.conf"
  printf '%s\n' "example.com" > "$custom"
  export OPENCODE_EGRESS_ALLOWLIST="$custom"
  run "$SCRIPT"
  assert_success
  assert_docker_log_contains "$custom:/etc/opencode/allowlist.conf:ro"
}

@test "--egress-allowlist flag overrides the environment variable" {
  local env_file="$BATS_TEST_TMPDIR/env-allowlist.conf"
  local flag_file="$BATS_TEST_TMPDIR/flag-allowlist.conf"
  printf '%s\n' "example.com" > "$env_file"
  printf '%s\n' "example.org" > "$flag_file"
  export OPENCODE_EGRESS_ALLOWLIST="$env_file"
  run "$SCRIPT" --egress-allowlist "$flag_file"
  assert_success
  assert_docker_log_contains "$flag_file:/etc/opencode/allowlist.conf:ro"
  refute_docker_log_contains "$env_file:/etc/opencode/allowlist.conf:ro"
}

@test "fails when --egress-allowlist is passed without a path argument" {
  run "$SCRIPT" --egress-allowlist
  assert_failure
  assert_output --partial "ERROR: --egress-allowlist requires a path argument."
}

@test "fails when the egress allowlist file does not exist" {
  run "$SCRIPT" --egress-allowlist "$BATS_TEST_TMPDIR/does-not-exist.conf"
  assert_failure
  assert_output --partial "ERROR: Egress allowlist not found or empty:"
}

@test "fails when the egress allowlist file is empty" {
  local empty="$BATS_TEST_TMPDIR/empty-allowlist.conf"
  : > "$empty"
  run "$SCRIPT" --egress-allowlist "$empty"
  assert_failure
  assert_output --partial "ERROR: Egress allowlist not found or empty:"
}

@test "does not start the gateway when the allowlist validation fails" {
  run "$SCRIPT" --egress-allowlist "$BATS_TEST_TMPDIR/does-not-exist.conf"
  assert_failure
  refute_docker_log_contains "network create --internal"
  refute_docker_log_contains "run -d --rm --name opencode-egress-gw-"
}

# --- Gateway readiness ---

@test "warns when the gateway does not report readiness in time" {
  export MOCK_DOCKER_GATEWAY_READY=0
  run "$SCRIPT"
  assert_success
  assert_output --partial "WARNING: egress gateway did not report readiness within timeout"
}
