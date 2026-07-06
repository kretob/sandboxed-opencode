---
name: architect
description: Use before any non-trivial change (new feature, refactor, dependency, or architecture decision). Drives technical design, writes a short proposal, and gets explicit sign-off before code is written.
---

# Architect Skill

## Purpose
Force a design pass before implementation to avoid throwaway code and scope drift.

## Workflow
1. Restate the requirement in 2-3 sentences to confirm understanding.
2. List 2-3 viable approaches (max) with trade-offs: complexity, blast radius, testability, dependency footprint.
3. Recommend one approach and state explicit assumptions.
4. Write a proposal to `docs/proposals/<slug>.md` with sections: Context, Options Considered, Decision, Acceptance Criteria (bullet list, testable), Risks.
5. Update `docs/proposals/index.md` with a one-line entry (date, slug, status: draft).
6. Stop and wait for explicit user approval ("approved", "go ahead", or similar) before handing off to the developer skill.

## Constraints
- Do not write implementation code in this skill.
- Do not install packages.
- Prefer standard library and already-installed Python packages over new dependencies; flag any new dependency explicitly in the proposal for approval.
- Keep proposals under 300 words; link to code/files instead of pasting large snippets.

## Output format
End every invocation with:
- Proposal file path
- One-line summary of the recommended approach
- Explicit question: "Approve this approach? (yes/no/revise)"
