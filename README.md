# Sandboxed OpenCode

This repository provides scripts to run [OpenCode](https://opencode.ai) securely inside a gVisor-sandboxed Docker container. This setup isolates OpenCode from your host machine while granting it controlled access to your working directory.

## Prerequisite Setup

### 1. Install Docker & gVisor
Run the setup script to install Docker, install the gVisor runtime (`runsc`), register it, and reload Docker:
```bash
./setup_gvisor.sh
```

### 2. Build the Docker Image & Install CLI Wrapper
Build the local `opencode-local` image and copy the `opencode` wrapper script to your `~/bin/` directory:
```bash
./prepare_docker_setup.sh
```
*Note: Ensure `~/bin` is added to your `PATH` (the script appends the export command to your `~/.bashrc`).*

### 3. Configuration
Place your configuration file at `~/.config/opencode/opencode.json`. You can use the provided `full_opencode.json` as a starting template.

---

## Running OpenCode

### Option A: Using Google Vertex AI
Ensure you have authenticated and configured your environment variables:
```bash
gcloud auth application-default login

export GOOGLE_CLOUD_PROJECT="your-project-id"
export VERTEX_LOCATION="europe-west1" # or define it inside opencode.json

opencode [arguments...]
```
*Note: Use `opencode -d /path/to/workspace` to mount a custom workspace directory.*

### Option B: Using LiteLLM
Configure your LiteLLM environment variables and run the LiteLLM-specific wrapper:
```bash
export LITE_LLM_BASE_URL="https://your-litellm-endpoint"
export LITE_LLM_API_KEY="your-api-key"

./opencode_litellm.sh [-d /path/to/workspace] [arguments...]
```
