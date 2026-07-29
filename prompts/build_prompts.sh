#!/usr/bin/env bash
# Combines each prompt in model_system_prompts/ with one or more
# shared prompt chunks from general_prompt_chunks/, and one chunk from
# agent_chunks/, writing the result to
# <OUTPUT_DIR>/<agent_chunk>_<model>.txt.
#
# To add more general chunks, append their filenames (relative to
# GENERAL_CHUNKS_DIR) to the GENERAL_CHUNKS array below.
#
# To add more agent chunks, append their filenames (relative to
# AGENT_CHUNKS_DIR) to the AGENT_CHUNKS array below. Each one produces its own
# set of output files, one per model system prompt.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODEL_DIR="$SCRIPT_DIR/model_prompts"
GENERAL_CHUNKS_DIR="$SCRIPT_DIR/general_prompt_chunks"
AGENT_CHUNKS_DIR="$SCRIPT_DIR/agent_chunks"
OUTPUT_DIR="$SCRIPT_DIR/full_system_prompts"

# Ordered list of prompt chunks to prepend to every generated prompt.
GENERAL_CHUNKS=(
  "sandboxed_opencode.txt"
  "available_tools_in_container.txt"
)

# List of agent-specific chunks. Each produces its own output file per model
# system prompt: <OUTPUT_DIR>/<agent_chunk>_<model>.txt.
AGENT_CHUNKS=(
  "build.txt"
  "plan.txt"
)

for model_file in "$MODEL_DIR"/*.txt; do
  model_name_stem="$(basename "$model_file" .txt)"

  for agent_chunk in "${AGENT_CHUNKS[@]}"; do
    agent_chunk_name="$(basename "$agent_chunk" .txt)"
    output_file="$OUTPUT_DIR/${agent_chunk_name}_${model_name_stem}.txt"

    {
      for chunk in "${GENERAL_CHUNKS[@]}"; do
        cat "$GENERAL_CHUNKS_DIR/$chunk"
        echo ""
      done
      cat "$AGENT_CHUNKS_DIR/$agent_chunk"
      echo ""
      cat "$model_file"
    } > "$output_file"

    echo "Wrote $output_file"
  done
done
