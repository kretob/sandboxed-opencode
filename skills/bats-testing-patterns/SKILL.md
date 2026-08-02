---
name: bats-testing-patterns
description: Conventions and non-obvious details for writing Bats (Bash Automated Testing System) tests. Use when writing or reviewing .bats test files.
---

# Bats Testing Conventions

## Running `bats`

Always first check, whether a `bats` directory exists that contains the binary as `bats/bin/bats`. 
Most likely place to look first is under `project-root/test/bats`. If true, run as `./test/bats/bin/bats`

## Temp Directory Variables (scope matters)

Bats auto-creates and auto-cleans these — never set them yourself:

- `BATS_TEST_TMPDIR` — unique per single test, wiped after that test.
- `BATS_FILE_TMPDIR` — shared across all tests in one `.bats` file.
- `BATS_SUITE_TMPDIR` — shared across the entire suite run.
- `BATS_RUN_TMPDIR` — root temp dir for the whole invocation (parent of the above).
- `BATS_TMPDIR` — general fallback temp location (often just `/tmp`/`$TMPDIR`).

Rule of thumb: use the narrowest-scoped tmpdir that satisfies the test to avoid
cross-test file collisions.

## Other Useful BATS_* Variables

- `BATS_TEST_FILENAME` / `BATS_TEST_DIRNAME` — path to current test file / its dir.
- `BATS_TEST_NAME` / `BATS_TEST_DESCRIPTION` — internal fn name / human description.
- `BATS_TEST_NUMBER` / `BATS_SUITE_TEST_NUMBER` — index within file / within suite.
- `BATS_TEST_TIMEOUT` — per-test timeout in seconds; set explicitly, e.g.
  `BATS_TEST_TIMEOUT=5 bats .` (this is the one variable you commonly DO set).
- `BATS_TEST_RETRIES` — retry count before marking a test failed.

## File Naming & Layout

- Name test files after the script they are testing with a `.bats` extension
  (e.g. `deploy.sh` -> `deploy.bats`), stored in `test/` dir.
- Put all `load` statements (bats-support, bats-assert, helpers) at the very top,
  before any `@test` blocks.
- Factor shared assertions/mocks/fixtures into `test_helper.bash`, loaded via
  `load 'test_helper'` — keep the test file itself free of utility code.

## Structuring a Test File

Use `#`-prefixed banner comments to divide a file into logical sections instead
of interleaving unrelated concerns:

```bash
#!/usr/bin/env bats

load 'test_helper'

# --- Setup / Teardown ---
setup() {
  export SCRIPT="${BATS_TEST_DIRNAME}/../bin/script.sh"
}

# --- Happy path tests ---
@test "parses valid JSON input" {
  run my_json_parser '{"key": "value"}'
  assert_success
}

# --- Error condition tests ---
@test "fails with missing file" {
  run my_function "/nonexistent/file.txt"
  assert_failure
}
```

## Test Writing Rules

- Maximum of two assertion paths per `@test`; split complex scenarios into multiple
  clearly named tests rather than one big test.
- Test name string = the exact behavior under test (shows up in failure output),
  not a vague label.
- Cover both success and failure/edge paths for each function, as separate tests.
- Prefer `run` + `bats-assert` helpers (`assert_success`, `assert_output --partial`)
  over raw `[ ]` checks — failure messages are far more readable.
- Reserve inline `#` comments for explaining *why* (nonstandard mocks, timing
  dependencies, workarounds) — not line-by-line narration of obvious code.

## Debugging Without Cluttering Tests

- Filter to one test while iterating: `bats file.bats -f 'pattern'`.
- Use `--verbose-run` for command tracing instead of adding temporary `echo`
  debug lines to the test file.
