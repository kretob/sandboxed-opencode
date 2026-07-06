---
name: skill-creator
description: Use when the user wants to create a new skill, turn a repeated workflow into a skill, or improve/tighten an existing SKILL.md.
---

# Skill Creator

A lightweight process for drafting, reviewing, and improving SKILL.md files. Focused on getting the fundamentals right. 

## Step 1: Capture Intent

Before writing anything, answer these four questions (ask the user if unclear):

1. What should this skill let the agent do?
2. When should it trigger — what tasks, keywords, or contexts?
3. What does a good output look like?
4. Is there an existing example in this conversation to extract steps from?

If the user says "turn what we just did into a skill," reconstruct the steps from the conversation instead of asking from scratch.

## Step 2: Write the Frontmatter

```
---
name: short-kebab-case-name
description: One or two sentences covering WHAT the skill does and WHEN to use it.
---
```

The description is the single most important line in the file — it is the only part loaded into context before the skill triggers, and it is what the agent matches against every request. Write it to answer two things at once: what the skill does, and in what situations to reach for it. Avoid vague verbs ("helps with X"); state the concrete action and trigger condition.

Weak: "Helps with code review."
Better: "Use after implementing a change and before opening a PR. Reviews the git diff for correctness, security, and convention adherence, and returns a pass/block verdict."

## Step 3: Write the Body

Keep the body under roughly 200 lines. If it's growing past that, split detail into a `references/` subfolder and point to it rather than inlining everything — the agent only needs to read a reference file when the task actually calls for it.

Structure the body around:

- **Purpose** — one sentence on why this skill exists.
- **Workflow** — numbered steps in the order the agent should execute them. Be concrete about inputs, tools, and stopping points (e.g., "wait for user approval before continuing").
- **Constraints** — what the skill must NOT do (scope limits, files to avoid touching, dependencies to avoid without asking).
- **Output format** — what the agent should report back at the end, so results are consistent across invocations.

## Step 4: Writing Style

Prefer imperative, plain instructions over rigid ALL-CAPS rules. Briefly explain *why* a step matters instead of just commanding it — this generalizes better across edge cases the skill wasn't explicitly written for, since the agent can reason about intent rather than pattern-match keywords. Write for repeated use across many different requests, not just the one example that inspired the skill — a skill overfit to a single example is not worth the context budget it costs at startup.

## Step 5: Bundle Only What's Reusable

Only add scripts, templates, or reference docs if they will genuinely be reused across invocations (e.g., a script every user of the skill would otherwise reinvent). Do not bundle speculative content "just in case" — every extra file is something the agent has to decide whether to read, and unused bundles add clutter without adding capability.

## Step 6: Sanity-Check Before Saving

Before finalizing, check:

- Does the description clearly state both the *what* and the *when*? Ambiguous descriptions cause both under-triggering (skill never used) and over-triggering (skill fires on unrelated requests).
- Is the body free of anything that belongs in the description instead ("when to use this" text should live in the frontmatter, not buried in the body)?
- Are constraints explicit about scope boundaries (files/dependencies/permissions the skill should not touch)?
- Is the whole file short enough that including it in context on every trigger is cheap relative to its value?

## Step 7: Light Testing (No Special Tooling Required)

Run the skill against two or three realistic prompts you'd actually type, including at least one near-miss prompt that shares keywords but should NOT trigger the skill. If it under-triggers, sharpen the description's trigger conditions. If it over-triggers on the near-miss, narrow the description's scope.

## Output format

When done, report:
- File path of the new/updated SKILL.md
- One-line summary of what changed and why
- The 2-3 test prompts you'd suggest trying, if not already run
