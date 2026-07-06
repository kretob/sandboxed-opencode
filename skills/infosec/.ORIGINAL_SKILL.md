---
name: infosec
description: Use before merging any change touching auth, data storage, network exposure, secrets, dependencies, or container/sandbox permissions. Read-only security and compliance audit. Returns APPROVED / REQUIRES CHANGES / APPROVED WITH EXCEPTION.
---

# Infosec Skill

## Purpose
Final read-only security gate before merge, aligned with running the agent in a restrictive container with limited access rights.

## Workflow
1. Run `!git diff` to see the actual change set.
2. Audit against these areas, skip any clearly not applicable and say why:
   - Secrets: no hardcoded keys/tokens/passwords; nothing added to files matching deny patterns (`.env`, `*.key`, `*.pem`, `credentials.*`, `secrets.*`)
   - Access control / permissions: any change widening file, network, or subprocess permissions beyond what's needed
   - Input handling: unsanitized input reaching shell commands, SQL, deserialization, or file paths
   - Dependency supply chain: new packages checked for maintenance status and known CVEs (report findings; do not attempt to auto-fix)
   - Network exposure: new open ports, outbound calls to unfamiliar hosts, or relaxed CORS/allowlist rules
   - Logging: sensitive data (PII, secrets, tokens) not written to logs
3. Cross-check against the sandbox's own permission rules (deny lists for `.git/*`, `sudo`, `curl`, `wget`, `git push`, etc.) — flag if the change tries to work around any of them.
4. Assign verdict:
   - APPROVED: no findings
   - REQUIRES CHANGES: specific fixes needed before merge
   - APPROVED WITH EXCEPTION: known risk accepted, must state the exception explicitly and why

## Constraints
- Strictly read-only — never edit code, `opencode.json`, or permission configs in this skill.
- Never execute network requests (`curl`, `wget`) as part of the audit itself.
- If evidence is insufficient to judge a category, say "insufficient evidence" rather than guessing pass/fail.

## Output format
- Verdict: APPROVED / REQUIRES CHANGES / APPROVED WITH EXCEPTION
- Findings table (category -> status -> detail)
- Any exceptions granted and rationale
