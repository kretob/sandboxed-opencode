---
name: python-local-venv
description: Use when working in Python projects. Detects .venv/ and ensures all Python commands use local binaries (.venv/bin/python, .venv/bin/ruff). Auto-lints after edits using project-configured tools.
---

# Python Local Virtual Environment

Ensures the agent uses project-local virtual environment binaries and auto-lints after every edit, keeping code consistent with project standards.

## Workflow

1. **Detect Python Project**
   - Before any Python-related task, check for `.venv/` directory in the project root
   - Also check for `pyproject.toml` as Python project indicator

2. **Resolve Command Paths**
   - If `.venv/` exists, prefix all tool commands with `.venv/bin/`:
     - `python` → `.venv/bin/python`
     - `pip` → `.venv/bin/pip`
     - `ruff` → `.venv/bin/ruff`
     - `mypy` → `.venv/bin/mypy`
     - `pytest` → `.venv/bin/pytest`
   - For any other Python tool, check `.venv/bin/` first

3. **Check for Project Tools**
   - Read `pyproject.toml` to identify configured tools (ruff, mypy, black, pytest, etc.)
   - Use only tools that are installed and configured in the project

4. **Ruff Configuration Defaults**
   - If ruff is needed but no configuration exists (no `ruff.toml`, `.ruff.toml`, or `[tool.ruff]` in `pyproject.toml`):
     - Apply the default configuration from [references/ruff-defaults.md](references/ruff-defaults.md)
     - Write it to `pyproject.toml` under `[tool.ruff]` or create `ruff.toml` per project convention
   - If ruff configuration already exists:
     - Leave it as-is unless the user explicitly requests a best-practice/improved configuration
     - Only then reference the defaults as a suggested upgrade, showing the diff before applying

5. **After Every File Edit**
   - Run the project's linter/formatter with auto-fix:
     - If ruff is configured: `.venv/bin/ruff check --fix .`
     - If another linter is configured, use its fix command
   - Run type checker if configured (e.g., `.venv/bin/mypy .`)

## Constraints

- **Never use global binaries** — always prefer `.venv/bin/<tool>` when `.venv/` exists
- **Never skip linting** — run linter with `--fix` after every edit to Python files
- **Check before assuming** — verify a tool exists in `.venv/bin/` before using it
- **Respect project configuration** — use tools and settings defined in `pyproject.toml`
- **Never silently overwrite ruff config** — only apply defaults when no config exists, or when explicitly asked to improve an existing one

## Output

After completing a Python task, report:
- Any issues that could not be auto-fixed
- If they were applied that ruff defaults were applied (and why: missing config vs explicit request)
