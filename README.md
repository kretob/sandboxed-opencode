# Sandboxed OpenCode

This repository provides scripts to run [OpenCode](https://opencode.ai) securely inside a sandboxed Docker container. This setup isolates OpenCode from your host machine while granting it controlled access to your working directory. Two sandbox runtimes are supported: [gVisor](https://gvisor.dev) (`runsc`, the default) and [Kata Containers](https://katacontainers.io) (`kata`).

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

#### A. Build the Docker Image
Build the local `opencode-local` image:
```bash
sudo docker build --no-cache -t opencode-local .
```
**Note:** If you customize the image name/tag, ensure you update the `IMAGE` variable at the top of the wrapper scripts (`opencode_google_vertex.sh` or `opencode_litellm.sh`).

#### B. Install the CLI Wrapper
Copy your chosen wrapper script (`opencode_google_vertex.sh` or `opencode_litellm.sh`) to your `~/bin/` directory as `opencode` and make it executable:
```bash
mkdir -p ~/bin
# For Google Vertex AI:
cp opencode_google_vertex.sh ~/bin/opencode
# OR for LiteLLM:
cp opencode_litellm.sh ~/bin/opencode

chmod +x ~/bin/opencode
```

#### C. Ensure `~/bin` is in your PATH
Add `~/bin` to your `PATH` by appending the following to your `~/.bashrc` (if not already there):
```bash
echo 'export PATH="$HOME/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
```

### 3. Configuration
Place your configuration file at the directory set by `OPENCODE_CONFIG` (default: `$HOME/.config/opencode`) at the beginning of the `opencode_*.sh` scripts. You can use the `opencode.json`s provided at [opencode-configs](https://codeberg.org/kretob/opencode-configs) as a starting template. Other configurations like `skills/` can be placed there, too.

### 4. Selecting the Sandbox Runtime
By default, the wrapper scripts run the container with the gVisor runtime (`runsc`). To use Kata Containers instead, set `OPENCODE_CONTAINER_RUNTIME=kata` before invoking `opencode`:
```bash
export OPENCODE_CONTAINER_RUNTIME="kata"

opencode [-d /path/to/workspace] [arguments...]
```
Make sure you installed the corresponding runtime first via `./scripts/setup_sandbox.sh` (see above).

### 5. Container User (UID/GID)
The container runs as the non-root `opencodeuser` baked into the image at a fixed **UID/GID `1000:1000`** (set via the `OPENCODE_UID`/`OPENCODE_GID` build args). The wrapper scripts pass this same UID/GID via `--user` so that the container `$HOME` is owned by the runtime user.

As a result, files the agent creates in the mounted workspace are owned by UID `1000` on the host. If your host user is not UID `1000`, either run `chown` afterwards or rebuild the image with matching build args and override at runtime:
```bash
sudo docker build --no-cache \
  --build-arg OPENCODE_UID=1001 --build-arg OPENCODE_GID=1001 \
  -t opencode-local .

export OPENCODE_CONTAINER_UID=1001
export OPENCODE_CONTAINER_GID=1001
```

---

## Running OpenCode

### Option A: Using Google Vertex AI
If you installed `opencode_google_vertex.sh` as your `opencode` wrapper, ensure you have authenticated and configured your environment variables:
```bash
gcloud auth application-default login

export GOOGLE_CLOUD_PROJECT="your-project-id"
export GOOGLE_VERTEX_LOCATION="europe-west1" # or define it inside opencode.json

opencode [-d /path/to/workspace] [arguments...]
```

### Option B: Using LiteLLM

If you installed `opencode_litellm.sh` as your `opencode` wrapper, set the endpoint URL and an API key, then run:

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

> If your command needs quoting or spaces in an argument, wrap it in a script and point `API_KEY_CMD` at that script's path instead.

**Alternative:** `LITE_LLM_API_KEY` — set the key directly:

```bash
export LITE_LLM_API_KEY="your-api-key"
```

Then run:

```bash
opencode [-d /path/to/workspace] [arguments...]
```

One of `API_KEY_CMD` or `LITE_LLM_API_KEY` must be set.

*Note: You can also run either wrapper script directly from the repository root (e.g., `./opencode_google_vertex.sh` or `./opencode_litellm.sh`) without installing them first.*

---

## Updating LiteLLM Model Parameters

For LiteLLM setups, you can use the helper script to fetch the latest cost and limit information directly from your LiteLLM proxy and update your local config (`opencode.json`):

```bash
export LITE_LLM_MODEL_INFO="your-bearer-token"
./scripts/update_litellm_models_info.sh [-c /path/to/opencode.json]
```

---

## Running Tests

The CLI wrappers can be tested using the [BATS (Bash Automated Testing System)](https://github.com/bats-core/bats-core) submodules included in this repository.

First, ensure git submodules are initialized and updated:
```bash
git submodule update --init --recursive
```

To run the test suite using the shipped BATS binary, execute:
```bash
./test/bats/bin/bats test/
```
