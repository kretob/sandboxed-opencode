#!/usr/bin/env bash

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
