# vLLM MI300X Platform

One-command deployment of vLLM on AMD Instinct MI300X GPUs using Kubernetes (k3s).

```bash
./install.sh
```

After ~15 minutes you have a production-ready OpenAI-compatible inference endpoint.

---

## Architecture

```
Client → Traefik Ingress → vLLM Service → vLLM Pod (ROCm/MI300X)
                                              ↑
                                    AMD GPU Operator
                                    (device plugin)
                                              ↑
                                    /dev/kfd + /dev/dri/render*

Monitoring: Prometheus → Grafana (NodePort 30300)
```

**Stack:** k3s · AMD GPU Operator · cert-manager · Traefik · kube-prometheus-stack · vLLM (ROCm)

---

## Requirements

| | |
|---|---|
| OS | Ubuntu 22.04 LTS |
| GPU | AMD Instinct MI300X |
| RAM | 32GB+ recommended |
| Disk | 200GB+ free |
| ROCm | 6.x installed on host |
| User | Non-root with sudo |

---

## Installation

### 1. Install ROCm on host (one-time)

```bash
wget https://repo.radeon.com/amdgpu-install/6.3.3/ubuntu/jammy/amdgpu-install_6.3.60303-1_all.deb
sudo apt install ./amdgpu-install_6.3.60303-1_all.deb
sudo amdgpu-install --usecase=rocm --no-dkms
sudo usermod -aG video,render $USER
sudo reboot
```

### 2. Configure

```bash
# Required: set your HuggingFace token (Llama is a gated model)
nano configs/model.env
# Set: HF_TOKEN="hf_your_token_here"
```

Get a token at https://huggingface.co/settings/tokens  
Request Llama access at https://huggingface.co/meta-llama/Llama-3.1-8B-Instruct

### 3. Deploy

```bash
chmod +x install.sh
./install.sh
```

---

## Endpoints

After install:

| Service | URL |
|---|---|
| OpenAI API | `http://<NODE_IP>:30800/v1` |
| API Docs | `http://<NODE_IP>:30800/docs` |
| Ingress | `http://vllm.local/v1` |
| Grafana | `http://<NODE_IP>:30300` (admin/admin123) |

---

## Usage

```bash
# List models
curl http://<NODE_IP>:30800/v1/models

# Chat completion
curl http://<NODE_IP>:30800/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "meta-llama/Llama-3.1-8B-Instruct",
    "messages": [{"role": "user", "content": "Hello!"}],
    "max_tokens": 100
  }'

# Python (OpenAI SDK)
from openai import OpenAI
client = OpenAI(base_url="http://<NODE_IP>:30800/v1", api_key="none")
response = client.chat.completions.create(
    model="meta-llama/Llama-3.1-8B-Instruct",
    messages=[{"role": "user", "content": "Hello!"}]
)
print(response.choices[0].message.content)
```

---

## Operations

```bash
./validate.sh                          # health check
./benchmark.sh                         # performance test
./upgrade.sh --model <new-model>       # change model
./upgrade.sh --image <new-image>       # upgrade vLLM
./uninstall.sh                         # remove platform
./uninstall.sh --remove-k8s --remove-data  # full clean
```

---

## Configuration

All config in `configs/`:

| File | Purpose |
|---|---|
| `cluster.env` | k3s version, storage, ingress host |
| `model.env` | Model ID, HF token, GPU count, resources |
| `monitoring.env` | Grafana password, retention |

---

## Project Structure

```
vllm-mi300x-platform/
├── install.sh          # one-command installer
├── uninstall.sh        # full removal
├── upgrade.sh          # rolling upgrade
├── validate.sh         # health checks
├── benchmark.sh        # performance benchmark
├── configs/
│   ├── cluster.env     # cluster settings
│   ├── model.env       # model & resource settings
│   └── monitoring.env  # monitoring settings
├── scripts/            # modular install scripts
├── kubernetes/         # K8s manifests (envsubst templates)
├── monitoring/         # Prometheus/Grafana config
└── docs/               # detailed documentation
```

---

## Documentation

- [Deployment Guide](docs/deployment.md) — detailed install steps, multi-GPU, model changes
- [Architecture](docs/architecture.md) — component diagram, networking, storage
- [Operations](docs/operations.md) — upgrade, rollback, backup, monitoring
- [Troubleshooting](docs/troubleshooting.md) — common issues and fixes

---

## Troubleshooting

```bash
# Pod not starting
kubectl describe pod -n vllm -l app=vllm
kubectl logs -n vllm -l app=vllm

# GPU not visible
kubectl get nodes -o json | jq '.items[].status.capacity["amd.com/gpu"]'
kubectl get pods -n kube-amd-gpu

# Full reset
./uninstall.sh --remove-k8s && ./install.sh
```

See [docs/troubleshooting.md](docs/troubleshooting.md) for detailed solutions.
