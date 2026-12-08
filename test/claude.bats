#!/usr/bin/env bats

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
  unset CLAUDE_CONTAINER_RUNTIME CLAUDE_SANDBOX_CONFIG CLAUDE_WORKSPACE_DIR
  unset CLAUDE_CONTAINER_UID CLAUDE_CONTAINER_GID CLAUDE_EGRESS_FILTER CLAUDE_EGRESS_ALLOWLIST
  unset CLAUDE_HAIKU_MODEL CLAUDE_SONNET_MODEL CLAUDE_OPUS_MODEL
  export LITE_LLM_BASE_URL="https://llm.example.com"
  export LITE_LLM_API_KEY="mock-api-key"
  export CLAUDE_MODEL="my-sonnet"
  DOCKER_CALL_LOG="$BATS_TEST_TMPDIR/docker-calls.log"
  export DOCKER_CALL_LOG
  SCRIPT="$BATS_TEST_DIRNAME/../claude.sh"
}

# --- Image, settings, and environment ---

@test "uses the Claude image and hardened runtime flags" {
  run "$SCRIPT"
  assert_success
  assert_output --partial "claude-local --settings"
  assert_output --partial "--runtime=runsc --user 1000:1000 --cpus=2.0"
  assert_output --partial "--cap-drop=ALL --pids-limit=256"
}

@test "routes the configured gateway root and model aliases to Claude" {
  export CLAUDE_HAIKU_MODEL="my-haiku"
  export CLAUDE_SONNET_MODEL="my-sonnet-alias"
  export CLAUDE_OPUS_MODEL="my-opus-alias"
  run "$SCRIPT"
  assert_success
  assert_output --partial "ANTHROPIC_BASE_URL=https://llm.example.com"
  assert_output --partial "ANTHROPIC_MODEL=my-sonnet"
  assert_output --partial "ANTHROPIC_DEFAULT_HAIKU_MODEL=my-haiku"
  assert_output --partial "ANTHROPIC_DEFAULT_SONNET_MODEL=my-sonnet-alias"
  assert_output --partial "ANTHROPIC_DEFAULT_OPUS_MODEL=my-opus-alias"
}

@test "creates an isolated writable Claude home with an absolute config path" {
  run "$SCRIPT"
  assert_success
  assert [ -d "$HOME/.config/claude" ]
  assert_output --partial "$HOME/.config/claude:/home/opencodeuser/claude-home"
  assert_output --partial "CLAUDE_CONFIG_DIR=/home/opencodeuser/claude-home/.claude"
  refute_output --partial "$HOME/.claude:"
}

@test "custom config path overrides the default and is persistent" {
  run "$SCRIPT" --config-dir "$BATS_TEST_TMPDIR/custom config"
  assert_success
  assert [ -d "$BATS_TEST_TMPDIR/custom config" ]
  assert_output --partial "$BATS_TEST_TMPDIR/custom config:/home/opencodeuser/claude-home"
}

@test "mounts a read-only key with the documented apiKeyHelper" {
  run "$SCRIPT"
  assert_success
  assert_output --partial ":/home/opencodeuser/.secrets/litellm-key:ro"
  assert_output --partial '"apiKeyHelper":"cat /home/opencodeuser/.secrets/litellm-key"'
  refute_output --partial "mock-api-key"
}

@test "strips a trailing newline from the mounted key and cleans it up" {
  export API_KEY_CMD="$BATS_TEST_TMPDIR/key-command"
  printf '%s\n' '#!/usr/bin/env bash' "printf '%s\\n' secret" > "$API_KEY_CMD"
  chmod +x "$API_KEY_CMD"
  export MOCK_KEY_CAPTURE="$BATS_TEST_TMPDIR/key-metadata"
  run "$SCRIPT" --no-egress-filter
  assert_success
  local key_file byte_count mode
  read -r key_file byte_count mode < "$MOCK_KEY_CAPTURE"
  assert [ "$byte_count" = 6 ]
  assert [ "$mode" = 600 ]
  assert [ ! -e "$key_file" ]
}

@test "never implicitly forwards host Claude authentication or provider variables" {
  export ANTHROPIC_API_KEY="host-key"
  export ANTHROPIC_AUTH_TOKEN="host-token"
  export CLAUDE_CODE_USE_VERTEX=1
  export GOOGLE_APPLICATION_CREDENTIALS="/host/credentials"
  run "$SCRIPT"
  assert_success
  refute_output --partial "ANTHROPIC_API_KEY="
  refute_output --partial "ANTHROPIC_AUTH_TOKEN="
  refute_output --partial "CLAUDE_CODE_USE_VERTEX="
  refute_output --partial "GOOGLE_APPLICATION_CREDENTIALS="
  refute_output --partial "host-key"
}

@test "disables nonessential traffic, updates, login and marketplace autoinstall" {
  run "$SCRIPT"
  assert_success
  assert_output --partial "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1"
  assert_output --partial "DISABLE_UPDATES=1"
  assert_output --partial "CLAUDE_CODE_DISABLE_OFFICIAL_MARKETPLACE_AUTOINSTALL=1"
  assert_output --partial "DISABLE_LOGIN_COMMAND=1"
  assert_output --partial "DISABLE_LOGOUT_COMMAND=1"
}

# --- Wrapper parsing and invocation ---

@test "passes Claude options verbatim after the boundary" {
  run "$SCRIPT" -- -p 'say hello' --runtime claude-value
  assert_success
  assert_output --partial "-p say hello --runtime claude-value"
  refute_output --partial "--runtime=claude-value"
}

@test "rejects Claude flags without the boundary" {
  run "$SCRIPT" -p "hello"
  assert_failure
  assert_output --partial "put Claude arguments after --"
}

@test "does not force a TTY for a noninteractive print run" {
  run "$SCRIPT" -- -p hello
  assert_success
  refute_output --partial " --rm -it "
  assert_output --partial " --rm -i --runtime=runsc"
}

@test "supports symlink launch and custom runtime, uid and gid" {
  local launcher="$BATS_TEST_TMPDIR/claude"
  ln -s "$SCRIPT" "$launcher"
  run "$launcher" --runtime kata --uid 1000 --gid 1000 -- -p hello
  assert_success
  assert_output --partial "--runtime=kata --user 1000:1000"
  assert_output --partial "claude-local --settings"
}

@test "rejects a missing model before starting docker" {
  unset CLAUDE_MODEL
  run "$SCRIPT"
  assert_failure
  assert_output --partial "Set CLAUDE_MODEL"
  refute_docker_log_contains "run --rm"
}

@test "rejects an empty key before starting docker" {
  export API_KEY_CMD="$BATS_TEST_TMPDIR/empty-key-command"
  printf '%s\n' '#!/usr/bin/env bash' 'exit 0' > "$API_KEY_CMD"
  chmod +x "$API_KEY_CMD"
  run "$SCRIPT"
  assert_failure
  assert_output --partial "LiteLLM key command returned an empty key"
  refute_docker_log_contains "run --rm"
}

@test "rejects a base URL that already contains the Claude API path" {
  export LITE_LLM_BASE_URL="https://llm.example.com/v1"
  run "$SCRIPT"
  assert_failure
  assert_output --partial "must be the gateway root"
}

# --- Egress lifecycle ---

@test "uses the internal gateway and injects the proxy environment" {
  run "$SCRIPT"
  assert_success
  assert_docker_log_contains "network create --internal --label io.sandboxed-code.managed=1"
  assert_output --partial "--network opencode-egress-net-"
  assert_output --partial "HTTPS_PROXY=http://172.30.0.5:3128"
  assert_output --partial "NO_PROXY=localhost,127.0.0.1"
  assert_output --partial "CLAUDE_CODE_PROXY_RESOLVES_HOSTS=1"
}

@test "cleans up the gateway after the Claude session" {
  printf -v MOCK_PROXY_IDS '%064d' 2
  printf -v MOCK_NETWORK_IDS '%064d' 3
  export MOCK_PROXY_IDS MOCK_NETWORK_IDS
  run "$SCRIPT"
  assert_success
  assert_docker_log_contains "rm -f $MOCK_PROXY_IDS"
  assert_docker_log_contains "network rm $MOCK_NETWORK_IDS"
}

@test "Claude startup sweeps an abandoned shared session without an egress gateway of its own" {
  export MOCK_SESSION_IDS=11111111-1111-4111-8111-111111111111
  printf -v MOCK_PROXY_IDS '%064d' 2
  export MOCK_PROXY_IDS
  run "$SCRIPT" --no-egress-filter
  assert_success
  assert_docker_log_contains "rm -f $MOCK_PROXY_IDS"
}

@test "accepts a selected allowlist without changing the default" {
  local allowlist="$BATS_TEST_TMPDIR/allowed.conf"
  printf '%s\n' 'llm.example.com' > "$allowlist"
  run "$SCRIPT" --egress-allowlist "$allowlist"
  assert_success
  assert_docker_log_contains "$allowlist:/etc/opencode/allowlist.conf:ro"
}

@test "refuses a missing allowlist before starting the gateway" {
  run "$SCRIPT" --egress-allowlist "$BATS_TEST_TMPDIR/missing.conf"
  assert_failure
  assert_output --partial "Egress allowlist not found or empty"
  refute_docker_log_contains "network create --internal"
}

@test "disabling egress filtering emits a warning and skips the proxy" {
  run "$SCRIPT" --no-egress-filter -- -p hello
  assert_success
  assert_output --partial "WARNING: Egress filtering is DISABLED"
  refute_output --partial "HTTPS_PROXY="
  refute_docker_log_contains "network create --internal"
}
