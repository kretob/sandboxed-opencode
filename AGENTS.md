# AGENTS.md

Guidance for agents working on this repo. Read before changing the wrapper or
the egress layer.

## What this project is

Scripts to run OpenCode or Claude Code inside hardened, sandboxed Docker
containers. The host wrappers `opencode.sh` and `claude.sh` build Docker run
invocations; `lib/param_parsing.sh` parses shared options. Both images are built
from `Dockerfile`, which has a shared `base` stage and separate `claude` and
`opencode` targets. Build with `--target opencode` for `opencode-local` and
`--target claude` for `claude-local`. The `opencode` stage is last, so a build
without `--target` defaults to the OpenCode image. Both containers run as
non-root `opencodeuser` (UID/GID 1000) with `--cap-drop=ALL`,
`no-new-privileges`, and CPU/memory/PID limits.

`claude.sh` runs the `claude-local` image via the shared LiteLLM key and
egress libraries. It accepts wrapper flags before `--`, then passes Claude CLI
arguments through. The Claude sandbox uses a dedicated writable home from
`CLAUDE_SANDBOX_CONFIG` (default `~/.config/claude`), not the host `~/.claude`.
The key stays in a read-only file mount and Claude reads it with `apiKeyHelper`.
Do not forward host Claude credentials or provider variables into the image.

- Runtimes: gVisor (`runsc`, default) and Kata. **gVisor is the tested target;
  Kata is not validated.**
- Providers: `litellm` (default) and `gcp` (Vertex AI).
- Host stays clean: all dependencies live in container images, not on the host.

## Egress allowlist (network security feature)

Default-on. Restricts container outbound traffic to an allowlist of domains.

**Architecture:** a squid forward-proxy sidecar (`egress/gateway/`) sits on both
the default bridge (internet) and a per-session `--internal` Docker network
(no route out). OpenCode runs only on the internal network and is forced through
the proxy via `HTTPS_PROXY`. Two independent controls: the
`--internal` network (no direct egress) and squid's `dstdomain` allowlist
(`egress/allowlist.conf`, the single source of truth).

- `--no-egress-filter` disables filtering (insecure; loudly warned).
- Session resources are named with `$$` and torn down via a combined EXIT trap.

### Non-obvious decisions & pitfalls

1. **Why a proxy, not L3 NAT.** A NAT gateway needs the container's default
   route pointed at it, which requires `CAP_NET_ADMIN` inside the container —
   incompatible with `--cap-drop=ALL`. An HTTPS proxy needs no caps and works
   because OpenCode honors `HTTPS_PROXY`.
2. **Squid must not start as root.** With `--cap-drop=ALL`, squid's privilege
   drop (`setgid`/`initgroups`) fails with EPERM and crashes. Fix: `USER squid`
   in the gateway Dockerfile so it never attempts the drop. Do **not** re-add
   SETUID/SETGID caps.
3. **Config must render to a writable path.** As uid `squid`, the entrypoint
   can't write `/etc/squid/`; it renders to `/tmp/squid.conf` and runs
   `squid -N -f /tmp/squid.conf`.
4. **Readiness cannot use `squid -k check`.** The config sets
   `pid_filename none`, so `-k` has no PID file and always fails. Detect
   readiness by grepping the logs for `Accepting HTTP Socket connections`.
5. **gVisor breaks embedded DNS (`127.0.0.11`).** The gateway is unreachable by
   container name under `runsc`. The wrapper resolves the gateway IP from the
   host (`docker inspect`) and injects it into the proxy env. See
   `egress/README.md`.
6. **Allowlist matching is exact & port-sensitive.** `dstdomain host` matches
   only that host; use a leading dot for subdomains. Non-443 targets must be
   added to squid's `SSL_ports`.

## Testing

No Docker in the dev container — network/runtime behavior must be tested on real
hardware under `--runtime runsc`. Wrapper logic is covered by BATS
(`./test/bats/bin/bats test/`). When touching egress, verify: allowlisted host
works, non-allowlisted denied (`TCP_DENIED`), direct egress impossible with proxy
unset, and no leftover `opencode-egress-*` containers/networks after exit.
