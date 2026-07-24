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
PROMPTS_DIR="$SCRIPT_DIR/../prompts"

AGENT_HEADER=$(cat <<EOF
---
description: Custom prompt <model> plan agent
mode: primary
model: <model>
permission:
  edit: deny
  bash: ask
---
EOF
)

for prompt_file in "$PROMPTS_DIR"/full_*.txt; do
  base="$(basename "$prompt_file")"          # e.g. full_anthropic.txt
  model="${base#full_}"                      # e.g. anthropic.txt
  model="${model%.txt}"                       # e.g. anthropic

  output_file="$SCRIPT_DIR/plan-$model.md"

  {
    echo "$AGENT_HEADER" | sed "s/description: planning agent with <model> system prompt/description: planning agent with $model system prompt/"
    echo
    cat "$prompt_file"
  } > "$output_file"

  echo "Wrote $output_file"
done
