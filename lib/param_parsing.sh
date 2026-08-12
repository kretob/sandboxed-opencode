#!/usr/bin/env bash


# ── Parse optional --dir / -d argument ────────────────────────────────────────
parse_script_args() {
    PASSTHROUGH_ARGS=()
    while [[ $# -gt 0 ]]; do
    case "$1" in
        -d|--dir)
        [[ -z "${2:-}" ]] && { echo "ERROR: --dir requires a path argument."; exit 1; }
        WORKSPACE_DIR="$(realpath "$2")"
        export WORKSPACE_DIR
        shift 2
        ;;
        *)
        PASSTHROUGH_ARGS+=("$1")
        shift
        ;;
    esac
    done

    # ── Ensure config dir + opencode.json exist ─────────────────────
    mkdir -p "$OPENCODE_CONFIG"
    if [[ ! -f "$OPENCODE_CONFIG/opencode.json" ]]; then
    echo "WARNING: No opencode.json found. Create $OPENCODE_CONFIG/opencode.json"
    fi
}


# ── Validate litellm parameters & create key temp file ────────────────────────
validate_litellm_params() {
    # ── Ensure Lite LMM base url is set ─────────────────────────────
    if [[ -z "${LITE_LLM_BASE_URL:-}" ]]; then
    echo "ERROR: 'LITE_LLM_BASE_URL' is not set."
    exit 1
    fi

    # ── API key injection ───────────────────────────────────────────
    if [[ -z "${API_KEY_CMD:-}" ]]; then
    api_key_cmd_array=(printf '%s' "${LITE_LLM_API_KEY:?ERROR: Set ENV \'LITE_LLM_API_KEY\' or \'API_KEY_CMD\' to inject api-key}")
    else
    # shellcheck disable=SC2206
    api_key_cmd_array=(${API_KEY_CMD})
    fi

    KEY_TMPFILE=$(mktemp -p /dev/shm opencode-key.XXXXXX)
    chmod 600 "$KEY_TMPFILE"
    trap 'shred -u "$KEY_TMPFILE" 2>/dev/null; rm -f "$KEY_TMPFILE"' EXIT

    "${api_key_cmd_array[@]}" > "$KEY_TMPFILE"
}


# ── Validate google vertex parameters (gcp) ───────────────────────────────────
validate_gcp_params() {
    if [[ ! -f "$GCP_ADC" ]]; then
    echo "ERROR: GCP Application Default Credentials not found at:"
    echo "  $GCP_ADC"
    echo "Run: gcloud auth application-default login"
    exit 1
    fi

    if [[ -z "${GOOGLE_CLOUD_PROJECT:-}" ]]; then
    echo "ERROR: GOOGLE_CLOUD_PROJECT is not set."
    echo "Run: export GOOGLE_CLOUD_PROJECT=<your-project-id>"
    exit 1
    fi

    # ── Ensure vertex location is defined in env or config ──────────
    if [[ -z "${GOOGLE_VERTEX_LOCATION:-}" ]]; then
    CONFIG_FILE="$OPENCODE_CONFIG/opencode.json"
    if [[ -f "$CONFIG_FILE" ]]; then
        PARSED_LOCATION=$(grep -oP '"location"\s*:\s*"\K[^"]+' "$CONFIG_FILE" || true)
        if [[ -n "$PARSED_LOCATION" ]]; then
        GOOGLE_VERTEX_LOCATION="$PARSED_LOCATION"
        else
        echo "ERROR: GOOGLE_VERTEX_LOCATION is not set."
        echo "Tried to retrieve location from config file at:"
        echo "  $CONFIG_FILE"
        echo "but failed to parse a value from the 'location' key."
        exit 1
        fi
    else
        echo "ERROR: GOOGLE_VERTEX_LOCATION is not set."
        echo "Tried to retrieve location from config file at:"
        echo "  $CONFIG_FILE"
        echo "but the configuration file does not exist."
        exit 1
    fi
    fi
}