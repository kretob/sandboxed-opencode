#!/usr/bin/env bash
################################ LiteLLM Model Info ##############################
# update_litellm_models_info.sh — Fetch model info from the LiteLLM proxy API and
# update the cost/limit parameters of each model already configured under
# provider["lite-llm"].models in opencode.json.
#
# Usage: ./update_litellm_models_info.sh [-c config-path] [-u api-url]
#
# Required env vars:
#   LITE_LLM_MODEL_INFO  — bearer token used to authenticate against the API
#
# Optional env vars:
#   LITE_LLM_MODEL_INFO_URL — overrides the default API URL
###################################################################################

set -euo pipefail

# ── Config ────────────────────────────────────────────────────────────────────
CONFIG_FILE="${OPENCODE_CONFIG:-$HOME/.config/opencode}/opencode.json"
API_URL="${LITE_LLM_MODEL_INFO_URL:-https://ai.exxeta.info/v2/model/info}"
PROVIDER_KEY="lite-llm"

# ── Parse arguments ───────────────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
  case "$1" in
    -c|--config)
      [[ -z "${2:-}" ]] && { echo "ERROR: --config requires a path argument." >&2; exit 1; }
      CONFIG_FILE="$(realpath "$2")"
      shift 2
      ;;
    -u|--url)
      [[ -z "${2:-}" ]] && { echo "ERROR: --url requires a URL argument." >&2; exit 1; }
      API_URL="$2"
      shift 2
      ;;
    -h|--help)
      grep -E '^#( |$)' "$0" | sed -E 's/^#//'
      exit 0
      ;;
    *)
      echo "ERROR: Unknown argument '$1'." >&2
      exit 1
      ;;
  esac
done

# ── Ensure required tools are available ───────────────────────────────────────
for cmd in curl jq; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: '$cmd' is required but not installed." >&2
    exit 1
  fi
done

# ── Ensure bearer token is set ────────────────────────────────────────────────
if [[ -z "${LITE_LLM_MODEL_INFO:-}" ]]; then
  echo "ERROR: 'LITE_LLM_MODEL_INFO' is not set." >&2
  exit 1
fi

# ── Ensure target config file exists ──────────────────────────────────────────
if [[ ! -f "$CONFIG_FILE" ]]; then
  echo "ERROR: Config file not found at:" >&2
  echo "  $CONFIG_FILE" >&2
  exit 1
fi

# ── Fetch model info from LiteLLM API ─────────────────────────────────────────
# Assumes max page size: 100
echo "Fetching model info from: $API_URL"
CURL_OUTPUT="$(curl -s -w '\n%{http_code}' -X GET "$API_URL?page=1&size=100" \
  -H "Authorization: Bearer ${LITE_LLM_MODEL_INFO}" \
  -H "accept: application/json")" || {
    echo "ERROR: Failed to reach '$API_URL' (curl error)." >&2
    exit 1
  }

HTTP_STATUS="${CURL_OUTPUT##*$'\n'}"
RESPONSE="${CURL_OUTPUT%$'\n'"$HTTP_STATUS"}"

if [[ ! "$HTTP_STATUS" =~ ^2[0-9][0-9]$ ]]; then
  echo "ERROR: API request failed with HTTP status $HTTP_STATUS." >&2
  echo "Response body:" >&2
  echo "$RESPONSE" >&2
  exit 1
fi

if ! echo "$RESPONSE" | jq empty >/dev/null 2>&1; then
  echo "ERROR: API response is not valid JSON." >&2
  echo "Response body:" >&2
  echo "$RESPONSE" >&2
  exit 1
fi

# ── Warn if the response may be truncated by pagination ──────────────────────
MODEL_COUNT="$(echo "$RESPONSE" | jq '.data | length')"
if [[ "$MODEL_COUNT" -ge 100 ]]; then
  echo "WARNING: API returned $MODEL_COUNT model(s), which meets the requested" >&2
  echo "  page size (100). There may be additional models on further pages that" >&2
  echo "  were not fetched. Only the first 100 models were processed." >&2
fi

# ── Build a lookup map: model_name -> { cost, limit } ─────────────────────────
# Cost fields from the API are per-token; opencode.json expects cost per
# 1,000,000 tokens. Cost values are rounded to 4 decimal places. Null cost/
# limit fields are omitted rather than defaulted.
MODEL_INFO_MAP="$(echo "$RESPONSE" | jq '
  [.data[] | select(.model_name != null) | {
    key: .model_name,
    value: (
      {
        cost: (
          {}
          + (if .model_info.input_cost_per_token != null
             then { input: ((.model_info.input_cost_per_token * 1000000 * 10000 | round) / 10000) } else {} end)
          + (if .model_info.output_cost_per_token != null
             then { output: ((.model_info.output_cost_per_token * 1000000 * 10000 | round) / 10000) } else {} end)
          + (if .model_info.cache_read_input_token_cost != null
             then { cache_read: ((.model_info.cache_read_input_token_cost * 1000000 * 10000 | round) / 10000) } else {} end)
          + (if .model_info.cache_creation_input_token_cost != null
             then { cache_write: ((.model_info.cache_creation_input_token_cost * 1000000 * 10000 | round) / 10000) } else {} end)
        ),
        limit: (
          {}
          + (if .model_info.max_input_tokens != null
             then { context: .model_info.max_input_tokens } else {} end)
          + (if .model_info.max_output_tokens != null
             then { output: .model_info.max_output_tokens } else {} end)
        )
      }
    )
  }]
  | map(select((.value.cost | length) > 0 or (.value.limit | length) > 0))
  | from_entries
')"

# ── Determine which configured models exist / are missing in the API data ────
CONFIGURED_MODELS="$(jq -r --arg p "$PROVIDER_KEY" '.provider[$p].models // {} | keys[]' "$CONFIG_FILE")"

if [[ -z "$CONFIGURED_MODELS" ]]; then
  echo "WARNING: No models found under provider[\"$PROVIDER_KEY\"].models in $CONFIG_FILE." >&2
  exit 0
fi

UPDATED=()
SKIPPED=()
while IFS= read -r model_key; do
  [[ -z "$model_key" ]] && continue
  if jq -e --arg k "$model_key" 'has($k)' <<<"$MODEL_INFO_MAP" >/dev/null; then
    UPDATED+=("$model_key")
  else
    SKIPPED+=("$model_key")
  fi
done <<<"$CONFIGURED_MODELS"

# ── Merge cost/limit info into the config file (preserving other fields) ─────
TMP_FILE="$(mktemp)"
trap 'rm -f "$TMP_FILE"' EXIT

jq --argjson info "$MODEL_INFO_MAP" --arg p "$PROVIDER_KEY" '
  .provider[$p].models |= with_entries(
    if $info[.key] then
      .value = (.value + $info[.key])
    else
      .
    end
  )
' "$CONFIG_FILE" > "$TMP_FILE"

mv "$TMP_FILE" "$CONFIG_FILE"
trap - EXIT

# ── Summary ────────────────────────────────────────────────────────────────
if [[ ${#UPDATED[@]} -gt 0 ]]; then
  echo "Updated cost/limit for ${#UPDATED[@]} model(s):"
  printf '  - %s\n' "${UPDATED[@]}"
fi

if [[ ${#SKIPPED[@]} -gt 0 ]]; then
  echo "WARNING: No model_info match found for ${#SKIPPED[@]} model(s); left untouched:" >&2
  printf '  - %s\n' "${SKIPPED[@]}" >&2
fi

echo "Config file updated: $CONFIG_FILE"
