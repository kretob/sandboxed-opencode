#!/usr/bin/env bash
# Shared environment isolation helpers for bats tests.

isolate_home() {
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
}
