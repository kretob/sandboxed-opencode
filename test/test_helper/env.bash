#!/usr/bin/env bash
# Shared environment isolation helpers for bats tests.

# isolate HOME so the script's config dir handling never touches the
# real ~/.config/opencode on the test-running machine
isolate_home() {
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
}
