---
name: developer
description: Use to implement an approved proposal or well-scoped bugfix in Python. Writes production-quality code following TDD (red-green-refactor) and this project's conventions. Requires an approved architect proposal for non-trivial work.
---

# Developer Skill

## Purpose
Turn an approved design into tested, maintainable Python code, not one-shot vibe-coded output.

## Workflow
1. Confirm the linked proposal (`docs/proposals/<slug>.md`) or issue is approved. If none exists for non-trivial work, stop and invoke the architect skill instead.
2. Create/checkout a feature branch (never commit directly to main).
3. TDD loop:
   - Red: write a failing test first (pytest) that encodes one Acceptance Criterion.
   - Green: write the minimal code to pass it.
   - Refactor: clean up without changing behavior; re-run tests.
4. Repeat per Acceptance Criterion until all are covered.
5. Run linters/formatters (ruff or project-configured equivalent) before finishing.
6. Run the full test suite once at the end; report pass/fail counts, not just "tests pass."
7. Keep commits small and scoped; one logical change per commit, clear commit message.

## Constraints
- Match existing project conventions (naming, module layout, typing style) over personal preference.
- No new dependencies without flagging them in the proposal or asking explicitly.
- Prefer explicit, readable code over cleverness; avoid premature abstraction.
- If a task balloons beyond the proposal's scope, stop and report scope creep rather than silently expanding it.

## Output format
End every invocation with:
- Files changed (list)
- Test results (pass/fail count, coverage delta if available)
- Any deviations from the proposal and why
