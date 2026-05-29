# Architecture

## Overview

Single-node Kubernetes cluster running vLLM on AMD Instinct MI300X GPUs, exposing an OpenAI-compatible inference API.

```
┌─────────────────────────────────────────────────────────────┐
│                        Client                               │
│         curl / OpenAI SDK / any HTTP client                 │
└──────────────────────┬──────────────────────────────────────┘
                       │ HTTP :30800 (NodePort) or
                       │ HTTP :80   (Traefik Ingress vllm.local)
┌──────────────────────▼──────────────────────────────────────┐
│                   Traefik Ingress                           │
│              (namespace: traefik, NodePort 30080)           │
└──────────────────────┬──────────────────────────────────────┘
                       │
┌──────────────────────▼──────────────────────────────────────┐
│              vLLM Service (NodePort 30800)                  │
│                   namespace: vllm                           │
└──────────────────────┬──────────────────────────────────────┘
                       │
┌──────────────────────▼──────────────────────────────────────┐
│                  vLLM Pod                                   │
│   Image: rocm/vllm-openai:latest                           │
│   - OpenAI-compatible API server (:8000)                   │
│   - Model: meta-llama/Llama-3.1-8B-Instruct               │
│   - Tensor Parallel across requested GPUs                  │
│   - /models → PVC (local-path, /data/models)               │
└──────────────────────┬──────────────────────────────────────┘
                       │ amd.com/gpu resource
┌──────────────────────▼──────────────────────────────────────┐
│              AMD GPU Operator (kube-amd-gpu)                │
│   - Device Plugin: exposes amd.com/gpu to scheduler        │
│   - Node Labeller: labels GPU topology                     │
│   - cert-manager: TLS for operator webhooks                │
└──────────────────────┬──────────────────────────────────────┘
                       │
┌──────────────────────▼──────────────────────────────────────┐
│         AMD Instinct MI300X Hardware                        │
│   /dev/kfd  /dev/dri/renderD*  ROCm driver                 │
└─────────────────────────────────────────────────────────────┘

Monitoring (namespace: monitoring)
  Prometheus ──scrapes──► vLLM /metrics
  Grafana    ──reads───► Prometheus  (NodePort 30300)
```

## Component Versions

| Component | Version |
|---|---|
| k3s | v1.31.4+k3s1 |
| Helm | v3.16.4 |
| AMD GPU Operator | latest (rocm/gpu-operator-charts) |
| cert-manager | v1.15.3 |
| kube-prometheus-stack | 65.1.1 |
| Traefik | latest stable |
| vLLM | rocm/vllm-openai:latest |

## Networking

| Service | Type | Port |
|---|---|---|
| vLLM API | NodePort | 30800 |
| Traefik HTTP | NodePort | 30080 |
| Traefik HTTPS | NodePort | 30443 |
| Grafana | NodePort | 30300 |
| Ingress host | DNS/hosts | vllm.local |

## Storage

- **PV**: `vllm-models-pv` — hostPath at `/data/models`, 200Gi, Retain policy
- **PVC**: `vllm-models-pvc` — bound to above PV, mounted at `/models` in pod
- **StorageClass**: `local-path` (built into k3s)

## GPU Resource Flow

```
ROCm Driver (host)
  └─► /dev/kfd + /dev/dri/renderD*
        └─► AMD GPU Operator (device plugin DaemonSet)
              └─► amd.com/gpu resource on Node
                    └─► vLLM Pod requests amd.com/gpu: N
                          └─► ROCm runtime inside container
```

## Security Notes

- vLLM pod runs with `supplementalGroups: [44, 109]` (video, render) for GPU device access
- HuggingFace token stored as Kubernetes Secret `hf-token`
- No network policies applied (single-node, add as needed for production)
