#!/usr/bin/env bash
# Combines each model system prompt in model_system_prompts/ with one or more
# shared prompt chunks from prompt_chunks/, writing the result to
# prompts/full_<model>.txt.
#
# To add more chunks in the future, just append their filenames (relative to
# CHUNKS_DIR) to the CHUNKS array below, in the order they should appear.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODEL_DIR="$SCRIPT_DIR/model_system_prompts"
CHUNKS_DIR="$SCRIPT_DIR/prompt_chunks"
OUTPUT_DIR="$SCRIPT_DIR"

# Ordered list of prompt chunks to prepend to every model system prompt.
CHUNKS=(
  "sandboxed_opencode.txt"
  "available_tools_in_container.txt"
)

for model_file in "$MODEL_DIR"/*.txt; do
  name="$(basename "$model_file")"
  output_file="$OUTPUT_DIR/full_$name"

  {
    for chunk in "${CHUNKS[@]}"; do
      cat "$CHUNKS_DIR/$chunk"
    done
    cat "$model_file"
  } > "$output_file"

  echo "Wrote $output_file"
done
