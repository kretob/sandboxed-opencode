# Sandboxed OpenCode and Claude Code

This repository provides wrappers to run [OpenCode](https://opencode.ai) or [Claude Code](https://code.claude.com) inside a sandboxed Docker container. The container gets the selected working directory and routes network access through an allowlisted gateway by default. Two runtimes are supported: [gVisor](https://gvisor.dev) (`runsc`, the tested default) and [Kata Containers](https://katacontainers.io) (`kata`, not validated here).

---

## Prerequisite Setup

### 1. Install Docker & a Sandbox Runtime
Run the setup script to install Docker and one or both sandbox runtimes. Pass `--gvisor`, `--kata`, or both:
```bash
./scripts/setup_sandbox.sh [--gvisor] [--kata]
```
If neither flag is passed, the script only installs Docker and warns that no sandbox runtime was configured (Docker's default, unsandboxed `runc` runtime would then apply).

To pin a specific version instead of installing the latest release, set `GVISOR_VERSION` and/or `KATA_VERSION` before running the script:
```bash
GVISOR_VERSION=20240101 KATA_VERSION=4.0.0 ./scripts/setup_sandbox.sh --gvisor --kata
```

**Note:** Kata Containers require hardware virtualization support (KVM). The setup script checks for `/dev/kvm` and prints a warning (not a hard failure) if it's missing — Kata will not function correctly without it. See the [Kata prerequisites docs](https://kata-containers.github.io/kata-containers/prerequisites/) for details.

### 2. Build the Docker Image & Install CLI Wrapper

#### A. Build the OpenCode Image
Build the local `opencode-local` image from the `opencode` target in the shared `Dockerfile`:
```bash
sudo docker build --no-cache --target opencode -t opencode-local .
```
**Note:** If you customize the image name/tag, update the `IMAGE` variable at the top of `opencode.sh`.

#### B. Install the CLI Wrapper
Create a symlink to the wrapper script `opencode.sh` in your `~/bin/` directory (or another directory in your `PATH`) as `opencode`. Make sure the script in the repository is executabled:
```bash
chmod +x opencode.sh
mkdir -p ~/bin
ln -sf "$(pwd)/opencode.sh" ~/bin/opencode
```

#### C. Ensure `~/bin` is in your PATH
Add `~/bin` to your `PATH` by appending the following to your `~/.bashrc` (if not already there):
```bash
echo 'export PATH="$HOME/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
```

**Note**: Make sure a potential local installation of OpenCode on `PATH` is not shadowing the new sandboxed variant.

### 3. Configuration
Place your configuration file at the directory set by `OPENCODE_CONFIG` (default: `$HOME/.config/opencode`). You can use the `opencode.json`s provided at [opencode-configs](https://codeberg.org/kretob/opencode-configs) as a starting template. Other configurations like `skills/` can be placed there, too.

### 4. Selecting the Sandbox Runtime
By default, the wrapper script runs the container with the gVisor runtime (`runsc`). To use Kata Containers instead, pass the `--runtime kata` flag or set the `OPENCODE_CONTAINER_RUNTIME=kata` environment variable.

### 5. Container User (UID/GID)
The container runs as the non-root `opencodeuser` baked into the image at a fixed **UID/GID `1000:1000`** (set via the `OPENCODE_UID`/`OPENCODE_GID` build args). The wrapper script passes this same UID/GID via `--user` so that the container `$HOME` is owned by the runtime user.

To override this, you can rebuild the image with matching build args, or pass custom values at runtime via `--uid`/`--gid` flags or `OPENCODE_CONTAINER_UID`/`OPENCODE_CONTAINER_GID` environment variables:
```bash
sudo docker build --no-cache \
  --target opencode \
  --build-arg OPENCODE_UID=1001 --build-arg OPENCODE_GID=1001 \
  -t opencode-local .
```

---

## Running OpenCode

Currently, two providers are supported: `litellm` (the default) and `gcp` (Google Vertex AI). You can select the provider using the `--provider` flag or the `OPENCODE_PROVIDER_TYPE` environment variable.

### Option A: Using LiteLLM (Default)

Set the endpoint URL and an API key, then run:

```bash
export LITE_LLM_BASE_URL="https://your-litellm-endpoint"
```

**Recommended:** `API_KEY_CMD` — a command that prints your API key to stdout:

```bash
export API_KEY_CMD='pass show lightllm/api-key'      # pass
export API_KEY_CMD='op read op://vault/item/api-key'  # 1Password CLI
export API_KEY_CMD='vault kv get -field=key secret/litellm'  # Vault
export API_KEY_CMD='cat /home/you/.secrets/litellm-key'      # plain file
```

**Note:** If your command needs quoting or spaces in an argument, wrap it in a script and point `API_KEY_CMD` at that script's path instead.

**Alternative:** `LITE_LLM_API_KEY` — set the key directly:

```bash
export LITE_LLM_API_KEY="your-api-key"
```

Then run:

```bash
opencode [-d /path/to/workspace] [arguments...]
```

One of `API_KEY_CMD` or `LITE_LLM_API_KEY` must be set.

---

### Option B: Using Google Vertex AI

Ensure you have authenticated, pass the `--provider gcp` flag, and configure your environment variables:

```bash
gcloud auth application-default login

export GOOGLE_CLOUD_PROJECT="your-project-id"
export GOOGLE_VERTEX_LOCATION="europe-west1" # or define it inside opencode.json

opencode --provider gcp [-d /path/to/workspace] [arguments...]
```

*Note: You can also run the wrapper script directly from the repository root (e.g., `./opencode.sh`) without installing it first.*

---

## Command-Line Arguments and Environment Variables

`opencode.sh` supports the following flags and corresponding environment variables:

| Flag | Environment Variable | Default | Description |
|---|---|---|---|
| `-d`, `--dir` | `OPENCODE_WORKSPACE_DIR` | `$(pwd)` | Host workspace directory mounted to `/workspace`. |
| `--mount-ro PATH` / `--mount-rw PATH` | — | — | Add a read-only / read-write directory under `/extra` using its resolved basename. Repeatable. |
| `--mount-ro-as PATH NAME` / `--mount-rw-as PATH NAME` | — | — | Add a read-only / read-write directory at `/extra/NAME`. Repeatable. |
| `--provider` | `OPENCODE_PROVIDER_TYPE` | `litellm` | AI provider to use (`litellm` or `gcp`). |
| `--runtime` | `OPENCODE_CONTAINER_RUNTIME` | `runsc` | Sandbox runtime (e.g. `runsc`, `kata`). |
| `--config-dir` | `OPENCODE_CONFIG` | `$HOME/.config/opencode` | Host config directory mounted to the container's config path. |
| `--uid` | `OPENCODE_CONTAINER_UID` | `1000` | User ID inside the container. |
| `--gid` | `OPENCODE_CONTAINER_GID` | `1000` | Group ID inside the container. |
| `--no-egress-filter` | `OPENCODE_EGRESS_FILTER` | `1` (enabled) | Set to `0` / pass the flag to disable the egress allowlist gateway (insecure). |
| `--egress-allowlist` | `OPENCODE_EGRESS_ALLOWLIST` | `egress/allowlist.conf` | Path to the domain allowlist used by the egress gateway. |

All other arguments are passed through directly to the OpenCode engine in the container.

### Additional directories

Both wrappers accept repeatable options for extra host directories:

```bash
opencode --mount-ro ../reference-docs --mount-rw-as ../shared-library shared
claude --mount-ro-as ../reference-docs docs --mount-rw ../shared-library -- -p 'Review /extra/docs'
```

`--mount-ro` and `--mount-rw` derive the name from the resolved host directory's
basename; the `-as` forms take an explicit name. Each directory appears at
`/extra/NAME`, while the main workspace remains at `/workspace`. Sources must
be existing directories. Names must be nonempty single path components other
than `.` or `..`, without `:` or a newline; source paths cannot contain `:`
or a newline either. Destination names must be unique, including between
derived and explicit names. Use an `-as` option for paths such as `/` that
have no usable basename. The wrapper prints each mount and access mode before
launch. OpenCode consumes these wrapper flags rather than passing them through;
for Claude, put them before `--`.

Tell the agent where to find an extra directory: mounting it does not
necessarily add it to the agent's project context or permissions. Host
UID/GID permissions still apply. A read-only mount prevents writes through
that mount, but the same files may remain writable through another writable
mount. Recursive read-only behavior for nested mounts depends on the Docker
and runtime setup and should be checked on the target host.

---

## Running Claude Code through LiteLLM

Build the `claude-local` image from the `claude` target in the shared `Dockerfile` (the build downloads the pinned Claude Code release):

```bash
sudo docker build --no-cache --target claude -t claude-local .
```

Install the wrapper as `claude` on your `PATH`. Claude Code itself does **not** need to be installed on the host:

```bash
chmod +x claude.sh
mkdir -p ~/bin
ln -sf "$(pwd)/claude.sh" ~/bin/claude
```

Use the **gateway root URL** (Claude appends `/v1/messages`), a LiteLLM key from `API_KEY_CMD` or `LITE_LLM_API_KEY` as described above, and a model alias served by LiteLLM:

```bash
export LITE_LLM_BASE_URL="https://your-litellm-endpoint"
export API_KEY_CMD='pass show litellm/api-key'
export CLAUDE_MODEL="your-sonnet-alias"
export CLAUDE_HAIKU_MODEL="your-haiku-alias" # optional; defaults to CLAUDE_MODEL
claude -d /path/to/workspace -- -p 'Summarize this project'
claude -- # interactive session in the current directory
```

Wrapper options go **before** `--`; Claude Code flags and prompts go **after** it. The wrapper accepts `-d`/`--dir`, `--runtime`, `--config-dir`, `--uid`, `--gid`, `--egress-allowlist`, `--no-egress-filter`, and the [additional directory options](#additional-directories). Unknown wrapper flags fail with an error. It uses a TTY when stdin and stdout are terminals, and runs without one for pipelines and `-p` invocations.

| Variable | Default | Purpose |
|---|---|---|
| `CLAUDE_SANDBOX_CONFIG` | `$HOME/.config/claude` | Dedicated persistent, writable sandbox home; `--config-dir` overrides it. This is **not** the host's `~/.claude`. |
| `CLAUDE_WORKSPACE_DIR` | Current directory | Mounted at `/workspace`; `-d` overrides it. |
| `CLAUDE_CONTAINER_RUNTIME` | `runsc` | `--runtime` overrides it. |
| `CLAUDE_CONTAINER_UID` / `CLAUDE_CONTAINER_GID` | `1000` / `1000` | `--uid` / `--gid` override these. Build the image with matching `OPENCODE_UID` and `OPENCODE_GID` args for another identity. |
| `CLAUDE_EGRESS_FILTER` | `1` | `--no-egress-filter` disables it. |
| `CLAUDE_EGRESS_ALLOWLIST` | `egress/allowlist.conf` | Selected allowlist; `--egress-allowlist` overrides it. |
| `CLAUDE_MODEL` | Required | LiteLLM model alias for `ANTHROPIC_MODEL`. |
| `CLAUDE_HAIKU_MODEL` | `CLAUDE_MODEL` | Alias for Claude's background/Haiku requests. |
| `CLAUDE_SONNET_MODEL` / `CLAUDE_OPUS_MODEL` | Unset | Optional overrides for Claude's Sonnet/Opus aliases. |

The sandbox home persists Claude settings, sessions, plugins, and other home-directory state. Claude reads settings from its `CLAUDE_CONFIG_DIR` inside that mount. The wrapper supplies `apiKeyHelper` as a per-session setting; it reads a read-only key file instead of placing the key in Docker environment arguments. The key file is mode `0600` and owned by the configured container UID/GID for the duration of the session. Processes running in that container can read it. The wrapper also disables nonessential traffic, updates, marketplace autoinstall, and login/logout commands.

Add the LiteLLM hostname to the selected egress allowlist yourself before running. The gateway and proxy are shared with OpenCode. Confirm LiteLLM accepts the key and model aliases with a live request; a gateway expecting Anthropic-format messages should serve `POST /v1/messages`. Docker and `runsc` are needed to validate the image, proxy, and API connectivity on the target host.

---

## Egress Allowlist

By default, `opencode.sh` runs the container with **no direct network
egress**. All outbound traffic is routed through a per-session Squid proxy
sidecar that only permits connections to the domains listed in
`egress/allowlist.conf` — everything else is denied. This is on by default
and requires no configuration beyond editing the allowlist to include your
LLM provider's host(s).

Two independent controls enforce this:
- The OpenCode container is attached only to an `--internal` Docker network
  with no route to the outside world (the backstop).
- The only path out is the gateway sidecar, which enforces the domain
  allowlist via Squid's `dstdomain` ACL on `CONNECT` (HTTPS) and HTTP
  requests.

Edit `egress/allowlist.conf` (one FQDN per line, `#` comments allowed, a
leading dot matches subdomains) to add or remove allowed destinations —
allowlist changes should go through code review, since this file is the
auditable contract for what the sandbox is allowed to reach. Edits take
effect on the next run without rebuilding any image.

To disable egress filtering entirely (e.g. for local debugging), pass
`--no-egress-filter` or set `OPENCODE_EGRESS_FILTER=0`. This prints a visible
warning, since it removes the egress backstop.

To use an allowlist file other than the repository default, pass
`--egress-allowlist /path/to/file` or set `OPENCODE_EGRESS_ALLOWLIST`.

**Note:** See [egress/README.md](egress/README.md) for full details regarding
the use and functioning of the egress allowlist.

---

## Updating LiteLLM Model Parameters

For LiteLLM setups, you can use the helper script to fetch the latest cost and limit information directly from your LiteLLM proxy and update your local config (`opencode.json`):

```bash
export LITE_LLM_MODEL_INFO="your-bearer-token"
./scripts/update_litellm_models_info.sh [-c /path/to/opencode.json]
```

---

## Running Tests

The CLI wrapper can be tested using the [BATS (Bash Automated Testing System)](https://github.com/bats-core/bats-core) submodules included in this repository.

First, ensure git submodules are initialized and updated:
```bash
git submodule update --init --recursive
```

To run the test suite using the shipped BATS binary, execute:
```bash
./test/bats/bin/bats test/
```
