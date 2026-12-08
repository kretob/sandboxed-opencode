# Egress Allowlist

By default, `opencode.sh` runs the OpenCode container with **no direct network
egress**. All outbound traffic must pass through a per-session Squid gateway
sidecar that only permits `CONNECT` tunnels (and plain HTTP) to the domains
listed in `egress/allowlist.conf`. Everything else is denied.

## The allowlist is the auditable contract

`egress/allowlist.conf` is version-controlled and is the single source of
truth for what the sandboxed container is allowed to reach. Adding a new
outbound destination (e.g. a different LLM provider host) requires a
reviewed diff to this file — it is not something that can be silently
changed at runtime without leaving a trace in git history.

Format: one FQDN per line, `#` starts a comment, blank lines are ignored. A
leading dot (e.g. `.googleapis.com`) matches the domain and all of its
subdomains (Squid `dstdomain` ACL semantics); a bare host (e.g.
`llm.example.com`) matches only that exact host.

## How enforcement works

Two independent controls are layered:

1. **`--internal` Docker network** — the OpenCode container is attached only
   to a private, internal-only network with no route to the outside world.
   This is the backstop: even if the proxy were bypassed, there is no path
   out.
2. **Squid domain allowlist** — the only way out is through the gateway
   sidecar (`opencode-egress-gw-<pid>`), which is bridged to both the
   internal network and the host's default (internet-reachable) bridge
   network. Squid's `dstdomain` ACL permits `CONNECT` (HTTPS) tunnels — and
   plain HTTP — only to hosts matching an entry in `allowlist.conf`;
   everything else gets a `403 Forbidden`.

The gateway image (`opencode-egress-gw`) is built automatically by
`opencode.sh` the first time it's needed, and reused on subsequent runs. The
allowlist file is bind-mounted read-only into the gateway container, so
editing `allowlist.conf` takes effect on the next run — no image rebuild
required.

## Disabling the filter

Pass `--no-egress-filter` (or set `OPENCODE_EGRESS_FILTER=0`) to fall back to
the container's default network egress with no proxy in front of it. This
prints a visible warning, since it removes the egress backstop entirely.
Use only for local debugging.

## Using a different allowlist file

Pass `--egress-allowlist /path/to/file` (or set
`OPENCODE_EGRESS_ALLOWLIST=/path/to/file`) to point at an allowlist file
other than the repository's default `egress/allowlist.conf`.

## Known constraint: non-runc runtimes break Docker embedded DNS

Under the gVisor runtime (`runsc`), Docker's embedded DNS at `127.0.0.11` does
**not** work. Docker relies on a host-side iptables DNAT rule to redirect that
address to its resolver which only works with the default `runc` runtime, but
gVisor's userspace netstack ignores it. As a result, resolving the gateway by
container name (`getent hosts <gateway>`) returns nothing inside the sandbox.
The same result is true for the katacontainers (`kata`) runtime.

The wrapper works around this by resolving the gateway's IP on the internal
network from the host (`docker inspect`) and passing it directly in the
`HTTPS_PROXY`/`HTTP_PROXY` env vars. Never address the gateway by name from
inside a `runsc` or `kata` container.

## Stale session cleanup

Both host wrappers sweep abandoned sessions before launch, including launches
with `--no-egress-filter`. The sweep only considers Docker resources labeled
`io.sandboxed-code.managed=1` with a matching session ID and role. It leaves
unlabeled legacy resources and sessions with a live sandbox alone. Docker
refuses to remove networks with remaining endpoints; the sweep does not
disconnect them.

The wrappers require host `flock` and coordinate through
`$HOME/.sandboxed-code-locks`. Use the same host user and home directory for
both wrappers against a given Docker daemon. Do not remove lock files while
either wrapper may be running. Host-local locks do not coordinate launchers
on different hosts sharing a remote daemon.
