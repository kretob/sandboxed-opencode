# Sandboxed OpenCode

This repository provides scripts to run [OpenCode](https://opencode.ai) securely inside a gVisor-sandboxed Docker container. This setup isolates OpenCode from your host machine while granting it controlled access to your working directory.

## Prerequisite Setup

### 1. Install Docker & gVisor
Run the setup script to install Docker, install the gVisor runtime (`runsc`), register it, and reload Docker:
```bash
./scripts/setup_gvisor.sh
```

### 2. Build the Docker Image & Install CLI Wrapper

#### A. Build the Docker Image
Build the local `opencode-local` image:
```bash
sudo docker build --no-cache -t opencode-local .
```
*Note: If you customize the image name/tag, ensure you update the `IMAGE` variable at the top of the wrapper scripts (`opencode_google_vertex.sh` or `opencode_litellm.sh`).*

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
If you installed `opencode_litellm.sh` as your `opencode` wrapper, configure your LiteLLM environment variables and run:
```bash
export LITE_LLM_BASE_URL="https://your-litellm-endpoint"
export LITE_LLM_API_KEY="your-api-key"

opencode [-d /path/to/workspace] [arguments...]
```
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
