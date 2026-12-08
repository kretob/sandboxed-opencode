#!/usr/bin/env bash

SANDBOX_OWNER_LABEL=io.sandboxed-code.managed
SANDBOX_SESSION_LABEL=io.sandboxed-code.session
SANDBOX_ROLE_LABEL=io.sandboxed-code.role

session_warning() {
    printf 'WARNING: sandbox cleanup: %s\n' "$*" >&2
}

# IDs returned by these exact label queries identify immutable Docker objects.
remove_session_resources() {
    local session=$1 own=${2:-0} sandboxes proxies networks id state attempt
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
    local kind role labels label_path
    local -a ids
    for role in sandbox proxy network; do
        case $role in
            sandbox) kind=container; ids=("${sandbox_ids[@]}") ;;
            proxy) kind=container; ids=("${proxy_ids[@]}") ;;
            network) kind=network; ids=("${network_ids[@]}") ;;
        esac
        label_path=.Config.Labels
        [[ $kind != network ]] || label_path=.Labels
        for id in "${ids[@]}"; do
            if [[ ! $id =~ ^[a-f0-9]{64}$ ]]; then
                session_warning "unexpected Docker ID for $session; skipped"
                return 0
            fi
            if ! labels=$(sudo docker "$kind" inspect --format \
                "{{index $label_path \"$SANDBOX_OWNER_LABEL\"}} {{index $label_path \"$SANDBOX_SESSION_LABEL\"}} {{index $label_path \"$SANDBOX_ROLE_LABEL\"}}" "$id") ||
               [[ $labels != "1 $session $role" ]]; then
                session_warning "could not verify labels on $id; skipped"
                return 0
            fi
        done
    done
    if [[ $own == 0 ]]; then
        for id in "${sandbox_ids[@]}"; do
            if ! state=$(sudo docker container inspect --format '{{.State.Status}}' "$id"); then
                session_warning "could not inspect sandbox $id; skipped"
                return 0
            fi
            case $state in
                created|exited|dead) ;;
                *) return 0 ;;
            esac
        done
    fi
    local -a rm_flags=()
    [[ $own == 0 ]] || rm_flags=(-f)
    for id in "${sandbox_ids[@]}"; do
        if ! sudo docker rm "${rm_flags[@]}" "$id" >/dev/null; then
            session_warning "could not remove sandbox $id; leaving its gateway and network"
            return 0
        fi
    done
    for id in "${proxy_ids[@]}"; do
        if ! sudo docker rm -f "$id" >/dev/null; then
            session_warning "could not remove proxy $id"
        fi
    done
    for id in "${network_ids[@]}"; do
        # Docker refuses removal while endpoints remain. Never disconnect them.
        for attempt in 1 2 3; do
            if sudo docker network rm "$id" >/dev/null 2>&1; then
                continue 2
            fi
            [[ $attempt == 3 ]] || sleep 0.2
        done
        session_warning "could not remove network $id (it may still have attached containers)"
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
            remove_session_resources "$session" 9>&-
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
    SESSION_LABELS=(--label "$SANDBOX_OWNER_LABEL=1" --label "$SANDBOX_SESSION_LABEL=$session")
}

end_sandbox_session() {
    [[ -n ${SANDBOX_SESSION:-} ]] || return 0
    remove_session_resources "$SANDBOX_SESSION" 1 {SANDBOX_LOCK_FD}>&-
    exec {SANDBOX_LOCK_FD}>&-
}

# ── Build the squid gateway image on demand ───────────────────────────────────
build_egress_gateway_image() {
    if ! sudo docker image inspect "$GATEWAY_IMAGE" >/dev/null 2>&1; then
    sudo docker build -t "$GATEWAY_IMAGE" "$REPO_ROOT/egress/gateway"
    fi
}


# ── Create internal network + squid sidecar, wait for readiness ──────────────
# Sets globals: NET, GATEWAY_CONTAINER, GATEWAY_IP.
start_egress_gateway() {
    NET="opencode-egress-net-$SANDBOX_SESSION"
    GATEWAY_CONTAINER="opencode-egress-gw-$SANDBOX_SESSION"

    sudo docker network create --internal "${SESSION_LABELS[@]}" --label "$SANDBOX_ROLE_LABEL=network" "$NET" >/dev/null

    sudo docker run -d --rm --name "$GATEWAY_CONTAINER" \
    "${SESSION_LABELS[@]}" --label "$SANDBOX_ROLE_LABEL=proxy" \
    --cap-drop=ALL --security-opt=no-new-privileges \
    -v "$EGRESS_ALLOWLIST:/etc/opencode/allowlist.conf:ro" \
    "$GATEWAY_IMAGE" >/dev/null

    sudo docker network connect "$NET" "$GATEWAY_CONTAINER"
    GATEWAY_IP="$(sudo docker inspect -f "{{(index .NetworkSettings.Networks \"$NET\").IPAddress}}" "$GATEWAY_CONTAINER")"
    export GATEWAY_IP

    for _ in $(seq 1 10); do
    if sudo docker logs "$GATEWAY_CONTAINER" 2>&1 | grep -q "Accepting HTTP Socket connections"; then
        return 0
    fi
    sleep 0.5
    done
    echo "WARNING: egress gateway did not report readiness within timeout" >&2
}
