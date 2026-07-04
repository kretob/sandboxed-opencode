#!/usr/bin/env bash
# setup_opencode_smolvm.sh
#
# One-time setup: creates a SmolVM microVM with OpenCode installed,
# copies your local opencode.json config into the VM, injects ADC
# credentials, and saves a snapshot for reuse on any machine.
#
# Prerequisites on the host:
#   - smolvm installed (v0.7.0)
#   - gcloud auth application-default login already done
#   - GOOGLE_CLOUD_PROJECT and VERTEX_LOCATION exported
#   - ~/.config/opencode/opencode.json already present and configured
#
# Usage:
#   export GOOGLE_CLOUD_PROJECT="my-project"
#   export VERTEX_LOCATION="europe-west1"
#   ./setup_opencode_smolvm.sh
#
# After setup, run OpenCode any time with:
#   ~/opencode.sh [/optional/path/to/project]

set -euo pipefail

VM_NAME="opencode-dev"
SNAPSHOT_NAME="opencode-ready"
HOST_OPENCODE_CONFIG="${HOME}/.config/opencode/opencode.json"
HOST_ADC="${HOME}/.config/gcloud/application_default_credentials.json"

##############################################################################
# 0. Validate host-side requirements
##############################################################################
echo "==> [1/7] Checking host prerequisites..."

: "${GOOGLE_CLOUD_PROJECT:?'GOOGLE_CLOUD_PROJECT is not set.'}"
: "${VERTEX_LOCATION:?'VERTEX_LOCATION is not set.'}"

command -v smolvm >/dev/null 2>&1 \
  || { echo "ERROR: smolvm not found. Install it first."; exit 1; }

[ -f "$HOST_OPENCODE_CONFIG" ] \
  || { echo "ERROR: $HOST_OPENCODE_CONFIG not found. Create it before running this script."; exit 1; }

[ -f "$HOST_ADC" ] \
  || { echo "ERROR: ADC credentials not found at $HOST_ADC. Run: gcloud auth application-default login"; exit 1; }

# Smoke-test the ADC token
gcloud auth application-default print-access-token >/dev/null 2>&1 \
  || { echo "ERROR: ADC token could not be obtained. Run: gcloud auth application-default login"; exit 1; }

echo "    Project : $GOOGLE_CLOUD_PROJECT"
echo "    Location: $VERTEX_LOCATION"
echo "    Config  : $HOST_OPENCODE_CONFIG"
echo "    ADC     : $HOST_ADC"

##############################################################################
# 1. Create the SmolVM
##############################################################################
echo ""
echo "==> [2/7] Creating SmolVM '$VM_NAME'..."
smolvm machine create --net "$VM_NAME" 2>/dev/null \
  --image ubuntu \
  --env GOOGLE_APPLICATION_CREDENTIALS=/root/.config/gcloud/application_default_credentials.json \
  --env GOOGLE_CLOUD_PROJECT="${GOOGLE_CLOUD_PROJECT}" \
  --env VERTEXAI_PROJECT="${GOOGLE_CLOUD_PROJECT}"\
  --env VERTEXAI_LOCATION="${VERTEX_LOCATION}" \
  || echo "    (VM already exists - continuing)"

##############################################################################
# 2 Start machine and install curl + bash
##############################################################################
echo ""
echo "==> [3/7] Installing curl + bash"
smolvm machine start --name "$VM_NAME"
smolvm machine exec --name "$VM_NAME" -- bash -c \
  'DEBIAN_FRONTEND=noninteractive apt-get update && apt-get install -y --no-install-recommends curl ca-certificates'

##############################################################################
# 3. Install OpenCode via the official install script
##############################################################################
echo ""
echo "==> [4/7] Installing OpenCode inside the VM..."

smolvm machine exec --name "$VM_NAME" -- bash -c "curl -fsSL https://opencode.ai/install | bash"
smolvm machine exec --name "$VM_NAME" -- bash -c "ln -sf /root/.opencode/bin/opencode /usr/local/bin/opencode"
echo "get version"
smolvm machine exec --name "$VM_NAME" -- bash -c "opencode --version"


##############################################################################
# 4. Copy the local opencode.json config into the VM
##############################################################################
echo ""
echo "==> [5/7] Copying opencode.json config into the VM..."

smolvm machine exec --name "$VM_NAME" -- bash -c 'mkdir -p /root/.config/opencode'
smolvm machine cp "$HOST_OPENCODE_CONFIG" "$VM_NAME":/root/.config/opencode/opencode.json
echo "    Config copied."

##############################################################################
# 5. Inject ADC credentials
##############################################################################
echo ""
echo "==> [6/7] Injecting Application Default Credentials into the VM..."

smolvm machine exec --name "$VM_NAME" -- bash -c 'mkdir -p /root/.config/gcloud'
smolvm machine cp "$HOST_ADC" "$VM_NAME":/root/.config/gcloud/application_default_credentials.json


echo "    ADC and env vars configured."

##############################################################################
# 6. Save a reusable snapshot
##############################################################################
echo ""
echo "==> [7/7] Saving snapshot '$SNAPSHOT_NAME' for reuse..."
smolvm snapshot create "$VM_NAME" --snapshot-id "$SNAPSHOT_NAME" --resume-source 2>/dev/null \
  || echo "    (Snapshot command not available in this smolvm version - skipping)"

##############################################################################
# 7. Create the daily-use launcher on the HOST
##############################################################################
LAUNCHER="$HOME/opencode.sh"
cat > "$LAUNCHER" << 'LAUNCHER_SCRIPT'
#!/usr/bin/env bash
# opencode.sh - launch OpenCode inside the SmolVM
# Usage: ./opencode.sh [/optional/path/to/project]
#
# ADC tokens expire after ~1 hour, so credentials are refreshed on every run.

set -euo pipefail

VM_NAME="opencode-dev"
HOST_ADC="${HOME}/.config/gcloud/application_default_credentials.json"

# Refresh ADC credentials
if [ -f "$HOST_ADC" ]; then
  smolvm machine cp "$HOST_ADC" "$VM_NAME":/root/.config/gcloud/application_default_credentials.json
fi

smolvm machine exec --name "$VM_NAME" -it -- bash -c "opencode"
LAUNCHER_SCRIPT

chmod +x "$LAUNCHER"

##############################################################################
# Done
##############################################################################
echo ""
echo "╔══════════════════════════════════════════════════════════╗"
echo "║  Setup complete!                                         ║"
echo "║                                                          ║"
echo "║  Snapshot saved as: $SNAPSHOT_NAME                       ║"
echo "║  To reuse on a new machine, restore the snapshot first:  ║"
echo "║    smolvm snapshot restore "$SNAPSHOT_NAME" --resume     ║"
echo "║                                                          ║"
echo "║  To start OpenCode at any time:                          ║"
echo "║    ~/opencode.sh                                         ║"
echo "╚══════════════════════════════════════════════════════════╝"
# TODO: Fix visualization after running ~/opencode.sh