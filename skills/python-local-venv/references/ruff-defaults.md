# Ruff Configuration Defaults

Default `[tool.ruff]` configuration to apply when a project uses ruff but has no existing configuration, or when the user explicitly requests a best-practice/improved ruff setup.

## When to Use

- **Apply directly** if ruff is needed but no `ruff.toml`, `.ruff.toml`, or `[tool.ruff]` section exists in `pyproject.toml`
- **Reference as suggestion only** if ruff is already configured and user asks for best-practice improvements

## Default Configuration

```toml
[tool.ruff]
line-length = 120
target-version = "py313"

[tool.ruff.lint]
select = ["ALL"]
ignore = [
    "D",        # pydocstyle - full docstring coverage not enforced
    "ANN101",   # missing type annotation for self
    "ANN102",   # missing type annotation for cls
    "COM812",   # trailing comma missing - conflicts with formatter
    "COM819",   # trailing comma prohibited - conflicts with formatter
    "ISC001",   # implicit string concatenation - conflicts with formatter
    "ISC002",   # implicit string concatenation - conflicts with formatter
    "E501",     # line-too-long - handled by formatter
    "E203",     # whitespace before punctuation - conflicts with formatter
    "PLR2004",  # magic-value-comparison
    "PLR0913",  # too-many-arguments
    "TD002",    # missing TODO author
    "TD003",    # missing TODO link
    "FBT",      # boolean-trap rules
]

[tool.ruff.lint.per-file-ignores]
"tests/**/*.py" = ["S101", "ARG"]
"test_*.py" = ["S101", "ARG"]

[tool.ruff.format]
quote-style = "double"
```
