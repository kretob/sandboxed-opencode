#!/usr/bin/env bash
# Shared helpers for LiteLLM-specific behaviors (API key injection via a
# mounted secrets file). Only loaded by test/opencode_litellm.bats, since
# this mechanism does not apply to the other wrapper scripts.

# Extracts the host-side path of the mounted secrets keyfile from the
# docker invocation captured in $output. Assumes `run` has already executed.
get_secrets_keyfile() {
  # shellcheck disable=SC2154 # $output is set by bats' `run` at test time
  [[ "$output" =~ -v\ ([^[:space:]]+):/home/opencodeuser/\.secrets/litellm-key:ro ]]
  echo "${BASH_REMATCH[1]}"
}
