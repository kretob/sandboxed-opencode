#!/bin/sh
set -eu
ALLOWLIST="${ALLOWLIST_FILE:-/etc/opencode/allowlist.conf}"
[ -f "$ALLOWLIST" ] || { echo "FATAL: allowlist not found: $ALLOWLIST" >&2; exit 1; }

# Collect non-comment, non-blank entries onto one space-separated line
domains="$(grep -vE '^\s*(#|$)' "$ALLOWLIST" | tr '\n' ' ')"
[ -n "$domains" ] || { echo "FATAL: allowlist is empty" >&2; exit 1; }

CONF=/tmp/squid.conf
sed "s|@@ALLOWED_DOMAINS@@|${domains}|" /etc/squid/squid.conf.tmpl > "$CONF"
echo "Egress allowlist active for: ${domains}" >&2
squid -N -f "$CONF"
