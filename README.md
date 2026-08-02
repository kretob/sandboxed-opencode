# Sandboxed OpenCode

This repository provides scripts to run [OpenCode](https://opencode.ai) securely inside a gVisor-sandboxed Docker container. This setup isolates OpenCode from your host machine while granting it controlled access to your working directory.

## Prerequisite Setup

### 1. Install Docker & gVisor
Run the setup script to install Docker, install the gVisor runtime (`runsc`), register it, and reload Docker:
```bash
./setup_gvisor.sh
```

### 2. Build the Docker Image & Install CLI Wrapper

#### A. Build the Docker Image
Build the local `opencode-local` image:
```bash
sudo docker build --no-cache -t opencode-local .
```
*Note: If you customize the image name/tag, ensure you update the `IMAGE` variable at the top of the wrapper scripts (`opencode_google_vertex.sh` or `opencode_litellm.sh`).*

#### B. Install the CLI Wrapper
Copy your chosen wrapper script (e.g., `opencode_litellm.sh`) to your `~/bin/` directory and make it executable:
```bash
mkdir -p ~/bin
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
Ensure you have authenticated and configured your environment variables:
```bash
gcloud auth application-default login

export GOOGLE_CLOUD_PROJECT="your-project-id"
export GOOGLE_VERTEX_LOCATION="europe-west1" # or define it inside opencode.json

opencode [-d /path/to/workspace] [arguments...]
```

### Option B: Using LiteLLM
Configure your LiteLLM environment variables and run the LiteLLM-specific wrapper:
```bash
export LITE_LLM_BASE_URL="https://your-litellm-endpoint"
export LITE_LLM_API_KEY="your-api-key"

./opencode_litellm.sh [-d /path/to/workspace] [arguments...]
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
