#!/usr/bin/env bash
# Generates agents/plan-<model>.md files from prompts/full_<model>.txt files,
# using agents/plan-claude.md as the header template.
#
# The header block (front-matter between the --- delimiters) is reused as-is,
# except:
#   - the "model:" field is emptied
#   - the model name ("claude") in the "description:" field is replaced with
#     the model name derived from the corresponding prompts/full_<model>.txt file

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROMPTS_DIR="$SCRIPT_DIR/../prompts/full_system_prompts/"

AGENT_HEADER=$(cat <<EOF
---
description: With custom system prompt
mode: primary
model: <model>
permission:
  edit: <edit_permission>
---
EOF
)

for prompt_file in "$PROMPTS_DIR"/*.txt; do
  base="$(basename "$prompt_file")"

  agent_name="${base%.txt}"

  output_file="$SCRIPT_DIR/$agent_name.md"

  case "$base" in
    plan*) edit_permission="deny" ;;
    build*) edit_permission="ask" ;;
    *) edit_permission="deny" ;;
  esac

  {
    echo "${AGENT_HEADER/<edit_permission>/$edit_permission}"
    echo
    cat "$prompt_file"
  } > "$output_file"

  echo "Wrote $output_file"
done
