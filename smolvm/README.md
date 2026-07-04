# Secure local OpenCode Setup

## Prerequisites

### KVM support
```bash
sudo apt install cpu-checker -y
kvm-ok
```

### Install SmolVM
```bash
curl -sSL https://celesto.ai/install.sh | bash
```

### Install OpenCode on host
```bash
curl -fsSL https://opencode.ai/install | bash
```

### Optional: Google Cloud authentication
```bash
gcloud auth application-default login
gcloud services enable aiplatform.googleapis.com
```


### Create Snapshot of VM based Opencode Setup
```bash
./setup_opencode_smolvm.sh
```

### Start Opencode via script
```bash
~/opencode.sh
```
