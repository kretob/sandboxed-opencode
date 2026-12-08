#!/usr/bin/env bash

# Additional bind mounts shared by both wrappers. Each array uses the same index.
EXTRA_MOUNT_SOURCES=()
EXTRA_MOUNT_NAMES=()
EXTRA_MOUNT_MODES=()

# Parse and validate one --mount-{ro,rw}[-as] option. The caller shifts by
# EXTRA_MOUNT_ARG_COUNT after this function returns.
parse_extra_mount_arg() {
    local flag="$1" source name mode existing
    case "$flag" in
        --mount-ro|--mount-ro-as) mode=ro ;;
        --mount-rw|--mount-rw-as) mode=rw ;;
    esac
    EXTRA_MOUNT_ARG_COUNT=2
    [[ "$flag" == *-as ]] && EXTRA_MOUNT_ARG_COUNT=3
    if [[ $# -lt $EXTRA_MOUNT_ARG_COUNT || -z "${2:-}" || "${2:-}" == --* ]]; then
        echo "ERROR: $flag requires a directory path." >&2
        return 1
    fi
    if [[ $EXTRA_MOUNT_ARG_COUNT -eq 3 && ( -z "${3:-}" || "${3:-}" == --* ) ]]; then
        echo "ERROR: $flag requires a directory path and a container-side name." >&2
        return 1
    fi
    if [[ "$2" == *$'\n'* || ! -d "$2" ]] ||
       ! IFS= read -r -d '' source < <(realpath -ze -- "$2"); then
        echo "ERROR: $flag source must be an existing directory: $2" >&2
        return 1
    fi
    # Docker's -v syntax uses ':' as a separator. Newlines would make the
    # pre-launch summary misleading, so reject those in resolved paths too.
    if [[ "$source" == *:* || "$source" == *$'\n'* ]]; then
        echo "ERROR: $flag source cannot contain ':' or a newline: $source" >&2
        return 1
    fi
    if [[ $EXTRA_MOUNT_ARG_COUNT -eq 3 ]]; then
        name="$3"
    else
        name="${source##*/}"
    fi
    if [[ -z "$name" || "$name" == . || "$name" == .. || "$name" == */* || "$name" == *:* || "$name" == *$'\n'* ]]; then
        echo "ERROR: $flag requires a valid single-component container-side name (use an -as flag if needed)." >&2
        return 1
    fi
    for existing in "${EXTRA_MOUNT_NAMES[@]}"; do
        if [[ "$name" == "$existing" ]]; then
            echo "ERROR: Duplicate extra mount destination: /extra/$name" >&2
            return 1
        fi
    done
    EXTRA_MOUNT_SOURCES+=("$source")
    EXTRA_MOUNT_NAMES+=("$name")
    EXTRA_MOUNT_MODES+=("$mode")
}

append_extra_mounts() {
    local i source destination mode
    for ((i = 0; i < ${#EXTRA_MOUNT_SOURCES[@]}; i++)); do
        source="${EXTRA_MOUNT_SOURCES[i]}"
        destination="/extra/${EXTRA_MOUNT_NAMES[i]}"
        mode="${EXTRA_MOUNT_MODES[i]}"
        volumes+=(-v "$source:$destination:$mode")
        printf 'Extra mount (%s): %q -> %q\n' "$mode" "$source" "$destination" >&2
    done
}

# ── Parse script flags (--dir, --runtime, --provider, --config-dir, --uid, --gid) ─
parse_script_args() {
    PASSTHROUGH_ARGS=()
    while [[ $# -gt 0 ]]; do
    case "$1" in
        --mount-ro|--mount-rw|--mount-ro-as|--mount-rw-as)
        parse_extra_mount_arg "$@"
        shift "$EXTRA_MOUNT_ARG_COUNT"
        ;;
        -d|--dir)
        [[ -z "${2:-}" ]] && { echo "ERROR: --dir requires a path argument."; exit 1; }
        WORKSPACE_DIR="$(realpath "$2")"
        export WORKSPACE_DIR
        shift 2
        ;;
        --runtime)
        [[ -z "${2:-}" ]] && { echo "ERROR: --runtime requires an argument."; exit 1; }
        RUNTIME="$2"
        export RUNTIME
        shift 2
        ;;
        --provider)
        [[ -z "${2:-}" ]] && { echo "ERROR: --provider requires an argument."; exit 1; }
        case "$2" in
            litellm|gcp) ;;
            *) echo "ERROR: --provider must be one of: litellm, gcp."; exit 1 ;;
        esac
        PROVIDER_TYPE="$2"
        export PROVIDER_TYPE
        shift 2
        ;;
        --config-dir)
        [[ -z "${2:-}" ]] && { echo "ERROR: --config-dir requires a path argument."; exit 1; }
        OPENCODE_CONFIG="$(realpath "$2")"
        export OPENCODE_CONFIG
        shift 2
        ;;
        --uid)
        [[ -z "${2:-}" ]] && { echo "ERROR: --uid requires an argument."; exit 1; }
        CONTAINER_UID="$2"
        export CONTAINER_UID
        shift 2
        ;;
        --gid)
        [[ -z "${2:-}" ]] && { echo "ERROR: --gid requires an argument."; exit 1; }
        CONTAINER_GID="$2"
        export CONTAINER_GID
        shift 2
        ;;
        --no-egress-filter)
        EGRESS_FILTER=0
        export EGRESS_FILTER
        shift
        ;;
        --egress-allowlist)
        [[ -z "${2:-}" ]] && { echo "ERROR: --egress-allowlist requires a path argument."; exit 1; }
        EGRESS_ALLOWLIST="$(realpath "$2")"
        export EGRESS_ALLOWLIST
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

    KEY_TMPFILE=$(mktemp -p /dev/shm "${1:-opencode}-key.XXXXXX")
    export KEY_TMPFILE
    chmod 600 "$KEY_TMPFILE"
    # The wrapper owns the EXIT trap for the key file and egress resources.

    if [[ "${1:-opencode}" == "claude" ]]; then
        # Command substitution strips trailing newlines from the helper value.
        local key
        key=$("${api_key_cmd_array[@]}")
        if [[ -z "$key" ]]; then
            echo "ERROR: LiteLLM key command returned an empty key." >&2
            return 1
        fi
        printf '%s' "$key" > "$KEY_TMPFILE"
    else
        "${api_key_cmd_array[@]}" > "$KEY_TMPFILE"
    fi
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


# ── Validate egress filtering parameters  ─────────────────────────────────────
validate_egress_params() {
    if [[ ! -s "$EGRESS_ALLOWLIST" ]]; then
    echo "ERROR: Egress allowlist not found or empty: $EGRESS_ALLOWLIST" >&2
    echo "Create/populate it, or pass --no-egress-filter to disable egress filtering." >&2
    exit 1
    fi
}
