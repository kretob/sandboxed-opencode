# OpenCode Secure Runner

This project provides a secure, sandboxed execution environment for the OpenCode AI coding assistant, leveraging Docker and gVisor for enhanced isolation.

## Setup Workflow

Follow these steps to set up and use the environment:

1. **Install gVisor**:
   Run this script to configure the host machine for secure container execution.
   ```bash
   ./setup_gvisor.sh
   ```
   *(Requires `sudo` privileges)*

2. **Build and Configure**:
   Run this script to build the Docker image and add the `opencode` command to your path.
   ```bash
   ./prepare_docker_setup.sh
   ```

3. **Run OpenCode**:
   Before running, ensure your GCP environment is configured:
   ```bash
   export GOOGLE_CLOUD_PROJECT=<your-project-id>
   export VERTEX_LOCATION=<your-location>
   gcloud auth application-default login
   ```
   and make sure you are using a valid opencode.json (default path: `~/.config/opencode/opencode.json`), for example 
   `google_vertex_eu_opencode.json` or `google_vertex_europe_west1_opencode.json` in the root of this repository.

   Now, you can use the `opencode` command from any directory:
   ```bash
   opencode
   ```
