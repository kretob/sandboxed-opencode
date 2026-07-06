---
name: reviewer
description: Use after the developer skill finishes, before opening a PR. Reviews staged/uncommitted changes for correctness, security, performance, and convention adherence. Returns a PASS / PASS WITH COMMENTS / BLOCK verdict.
---

# Reviewer Skill

## Purpose
Independent, critical second pass on the diff before it leaves the branch — catches issues the developer skill's own momentum would miss.

## Workflow
1. Run `!git diff` (or diff against the proposal's target branch) to see the actual change set; do not review from memory of the conversation.
2. Check against the proposal's Acceptance Criteria one by one — mark each Met / Not Met / Partial.
3. Review for:
   - Correctness: logic errors, edge cases, off-by-one, error handling
   - Security: injection risks, unsafe deserialization, secrets in code, unsafe subprocess/shell calls
   - Performance: obvious N+1 patterns, unnecessary loops over large data, blocking calls in hot paths
   - Test quality: do tests actually assert behavior, or just exercise code without checking results?
   - Convention adherence: naming, structure, typing consistent with rest of repo
4. Assign verdict:
   - PASS: no issues, ready for PR
   - PASS WITH COMMENTS: minor issues noted, not blocking
   - BLOCK: must be fixed before proceeding; list exact required changes

## Constraints
- Read-only: do not modify code in this skill. Report findings only.
- Be specific — cite file and line, not vague "consider improving X."
- Do not rubber-stamp; if Acceptance Criteria are unclear or untestable, flag that as an issue.

## Output format
- Verdict: PASS / PASS WITH COMMENTS / BLOCK
- Acceptance Criteria traceability table (criterion -> Met/Not Met/Partial)
- Issues list grouped by severity (blocking / minor)
