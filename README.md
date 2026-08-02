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
Place your configuration file at the directory set by `OPENCODE_CONFIG` (default: `$HOME/.config/opencode`) at the beginning of the opencode.sh scripts. You can use the provided `full_opencode.json` as a starting template. Other configurations like `skills/` can be placed there, too.

### 4. Custom System Prompts
OpenCode supports custom system prompts to tailor agent behavior for different modes (`plan`/`build`) and models. Pre-built prompt files are provided in the `agents/` directory.

To use them, copy the desired `.md` files into either:
- Your user configuration directory: `~/.config/opencode/agents/`
- Or a project-specific directory: `.opencode/agents/`

```bash
# User-level (applies globally)
mkdir -p ~/.config/opencode/agents
cp agents/*.md ~/.config/opencode/agents/

# Project-level (applies only to this project)
mkdir -p .opencode/agents
cp agents/*.md .opencode/agents/
```

Each file's frontmatter defines its `description`, `mode`, `model`, and `permission` settings (e.g., `plan_*.md` files deny edits for read-only planning, while `build_*.md` files allow full read/write access).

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
