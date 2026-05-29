# Deployment Guide

## Prerequisites

- Ubuntu 22.04 LTS (fresh install recommended)
- AMD Instinct MI300X GPU(s) installed
- ROCm driver installed on host (ROCm 6.x recommended)
- Non-root user with `sudo` privileges
- Internet access
- HuggingFace account with Llama model access approved

## Quick Start

```bash
git clone <this-repo> vllm-mi300x-platform
cd vllm-mi300x-platform

# 1. Set your HuggingFace token (required for Llama)
nano configs/model.env   # set HF_TOKEN="hf_..."

# 2. Run
chmod +x install.sh
./install.sh
```

That's it. The installer handles everything.

## Pre-flight: ROCm Driver

The AMD GPU Operator manages the Kubernetes device plugin, but the **ROCm driver must be installed on the host** before running `./install.sh`.

```bash
# Install ROCm 6.x on Ubuntu 22.04
wget https://repo.radeon.com/amdgpu-install/6.3.3/ubuntu/jammy/amdgpu-install_6.3.60303-1_all.deb
sudo apt install ./amdgpu-install_6.3.60303-1_all.deb
sudo amdgpu-install --usecase=rocm --no-dkms
sudo usermod -aG video,render $USER
# Reboot required
sudo reboot
```

Verify after reboot:
```bash
rocm-smi
rocminfo | grep "Device Type.*GPU"
```

## Configuration

All configuration lives in `configs/`:

### configs/model.env — Change model or resources

```bash
MODEL_ID="meta-llama/Llama-3.1-8B-Instruct"   # any HF model
HF_TOKEN="hf_your_token_here"
TENSOR_PARALLEL_SIZE=1                          # set to GPU count for multi-GPU
GPU_MEMORY_UTILIZATION="0.90"
MAX_MODEL_LEN=8192
GPU_COUNT=1
```

### configs/cluster.env — Kubernetes settings

```bash
STORAGE_PATH="/data/models"    # where models are cached on disk
STORAGE_SIZE="200Gi"
INGRESS_HOST="vllm.local"
```

### configs/monitoring.env — Monitoring settings

```bash
GRAFANA_ADMIN_PASSWORD="admin123"   # change this
```

## Installation Steps (what install.sh does)

| Step | Action |
|---|---|
| 1 | Validate Ubuntu OS |
| 2 | Install system packages, configure kernel |
| 3 | Install k3s (single-node Kubernetes) |
| 4 | Install Helm |
| 5 | Deploy Traefik ingress controller |
| 6 | Install cert-manager + AMD GPU Operator |
| 7 | Validate ROCm / GPU visibility |
| 8 | Create `vllm` namespace |
| 9 | Create model storage (PV/PVC) |
| 10 | Deploy Prometheus + Grafana |
| 11 | Deploy vLLM (downloads model on first run) |
| 12 | Wait for vLLM readiness (up to 10 min) |
| 13 | Run health checks |
| 14 | Run sample inference |
| 15 | Print endpoint URLs |

## Flags

```bash
./install.sh --skip-monitoring   # skip Prometheus/Grafana
./install.sh --skip-gpu-wait     # skip GPU validation (useful if ROCm not yet installed)
```

## Post-Install Verification

```bash
./validate.sh

# Manual API test
NODE_IP=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
curl http://${NODE_IP}:30800/v1/models
curl http://${NODE_IP}:30800/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"meta-llama/Llama-3.1-8B-Instruct","messages":[{"role":"user","content":"Hello!"}],"max_tokens":50}'
```

## Changing the Model

1. Edit `configs/model.env` — update `MODEL_ID` and `HF_TOKEN`
2. Run `./upgrade.sh --model <new-model-id>`

Or for a full redeploy:
```bash
kubectl delete deployment vllm -n vllm
./scripts/deploy_vllm.sh
```

## Multi-GPU Setup

For multiple MI300X GPUs:

```bash
# In configs/model.env:
TENSOR_PARALLEL_SIZE=4   # number of GPUs
GPU_COUNT=4
MEMORY_REQUEST="64Gi"
MEMORY_LIMIT="192Gi"
```

Then redeploy: `./upgrade.sh`
