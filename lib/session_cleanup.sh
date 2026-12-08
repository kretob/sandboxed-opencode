#!/usr/bin/env bash

SANDBOX_OWNER_LABEL=io.sandboxed-code.managed
SANDBOX_SESSION_LABEL=io.sandboxed-code.session
SANDBOX_ROLE_LABEL=io.sandboxed-code.role

session_warning() {
    printf 'WARNING: sandbox cleanup: %s\n' "$*" >&2
}

container_is_absent() {
    local listed
    if ! listed=$(sudo docker container ls -aq --no-trunc --filter "id=$1"); then
        return 2
    fi
    [[ -z $listed ]] && return 0
    [[ $listed == "$1" ]] && return 1
    return 2
}

remove_session_network() {
    local id=$1 attempt error
    for ((attempt = 1; attempt <= 3; attempt++)); do
        if error=$(sudo docker network rm "$id" 2>&1); then
            return 0
        fi
        (( attempt == 3 )) || sleep 0.2
    done
    session_warning "could not remove network $id after 3 attempts: $error"
}

# Label filters select this session's resources; full IDs pin later operations to them.
remove_session_resources() {
    local session=$1 cleanup_mode=${2:-sweep} sandboxes proxies networks id state
    case $cleanup_mode in
        sweep|exit) ;;
        *)
            session_warning "unknown cleanup mode '$cleanup_mode'; leaving resources for $session"
            return 0
            ;;
    esac
    local -a filters=(--filter "label=$SANDBOX_OWNER_LABEL=1"
        --filter "label=$SANDBOX_SESSION_LABEL=$session")
    if ! sandboxes=$(sudo docker container ls -aq --no-trunc "${filters[@]}" --filter "label=$SANDBOX_ROLE_LABEL=sandbox") ||
       ! proxies=$(sudo docker container ls -aq --no-trunc "${filters[@]}" --filter "label=$SANDBOX_ROLE_LABEL=proxy") ||
       ! networks=$(sudo docker network ls -q --no-trunc "${filters[@]}" --filter "label=$SANDBOX_ROLE_LABEL=network"); then
        session_warning "could not list resources for $session"
        return 0
    fi

    local -a sandbox_ids=() proxy_ids=() network_ids=()
    [[ -z $sandboxes ]] || mapfile -t sandbox_ids <<< "$sandboxes"
    [[ -z $proxies ]] || mapfile -t proxy_ids <<< "$proxies"
    [[ -z $networks ]] || mapfile -t network_ids <<< "$networks"
    for id in "${sandbox_ids[@]}" "${proxy_ids[@]}" "${network_ids[@]}"; do
        if [[ ! $id =~ ^[a-f0-9]{64}$ ]]; then
            session_warning "unexpected Docker ID for $session; skipped"
            return 0
        fi
    done
    if [[ $cleanup_mode == sweep ]]; then
        for id in "${sandbox_ids[@]}"; do
            if ! state=$(sudo docker container inspect --format '{{.State.Status}}' "$id"); then
                if container_is_absent "$id"; then
                    continue
                fi
                session_warning "could not inspect sandbox $id; it may still exist, leaving its gateway and network"
                return 0
            fi
            case $state in
                created|exited|dead) ;;
                *)
                    session_warning "sandbox $id is not stopped ($state); leaving its gateway and network"
                    return 0
                    ;;
            esac
        done
    fi
    local -a rm_flags=()
    [[ $cleanup_mode == sweep ]] || rm_flags=(-f)
    for id in "${sandbox_ids[@]}"; do
        if ! sudo docker rm "${rm_flags[@]}" "$id" >/dev/null; then
            if container_is_absent "$id"; then
                continue
            fi
            session_warning "could not remove sandbox $id; leaving its gateway and network"
            return 0
        fi
    done
    for id in "${proxy_ids[@]}"; do
        if ! sudo docker rm -f "$id" >/dev/null; then
            if container_is_absent "$id"; then
                continue
            fi
            session_warning "could not remove proxy $id; it may still exist, leaving its network"
            return 0
        fi
    done
    # Docker refuses removal while endpoints remain. Never disconnect them.
    for id in "${network_ids[@]}"; do
        remove_session_network "$id"
    done
}

sweep_sandbox_sessions() {
    local containers networks session id network_sessions=''
    if ! containers=$(sudo docker container ls -a --filter "label=$SANDBOX_OWNER_LABEL=1" \
        --format "{{.Label \"$SANDBOX_SESSION_LABEL\"}}") ||
       ! networks=$(sudo docker network ls -q --no-trunc --filter "label=$SANDBOX_OWNER_LABEL=1"); then
        session_warning 'could not discover abandoned sessions'
        return 0
    fi
    while IFS= read -r id; do
        [[ $id =~ ^[a-f0-9]{64}$ ]] || continue
        if session=$(sudo docker network inspect --format "{{index .Labels \"$SANDBOX_SESSION_LABEL\"}}" "$id"); then
            network_sessions+="$session"$'\n'
        fi
    done <<< "$networks"
    while IFS= read -r session; do
        [[ $session =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]] || continue
        (
            flock -n 9 || exit 0
            remove_session_resources "$session" sweep 9>&-
        ) 9>>"$SANDBOX_LOCK_DIR/$session.lock" || session_warning "could not lock session $session"
    done < <(printf '%s\n' "$containers" "$network_sessions" | sort -u)
}

begin_sandbox_session() {
    SANDBOX_LOCK_DIR="$HOME/.sandboxed-code-locks"
    (umask 077; mkdir -p -- "$SANDBOX_LOCK_DIR") || return 1
    if [[ -L $SANDBOX_LOCK_DIR || ! -O $SANDBOX_LOCK_DIR || $(stat -c '%a' "$SANDBOX_LOCK_DIR") != 700 ]]; then
        printf 'ERROR: sandbox lock directory must be private: %s\n' "$SANDBOX_LOCK_DIR" >&2
        return 1
    fi
    if ! command -v flock >/dev/null; then
        printf 'ERROR: flock is required to coordinate sandbox cleanup.\n' >&2
        return 1
    fi
    sweep_sandbox_sessions
    local session
    IFS= read -r session < /proc/sys/kernel/random/uuid || return 1
    exec {SANDBOX_LOCK_FD}>>"$SANDBOX_LOCK_DIR/$session.lock" || return 1
    flock -n "$SANDBOX_LOCK_FD" || return 1
    SANDBOX_SESSION=$session
    # shellcheck disable=SC2034
    SESSION_LABELS=(--label "$SANDBOX_OWNER_LABEL=1" --label "$SANDBOX_SESSION_LABEL=$session")
}

end_sandbox_session() {
    [[ -n ${SANDBOX_SESSION:-} ]] || return 0
    remove_session_resources "$SANDBOX_SESSION" exit {SANDBOX_LOCK_FD}>&-
    exec {SANDBOX_LOCK_FD}>&-
}
