# Operations Guide

## Daily Operations

### Check cluster health
```bash
./validate.sh
kubectl get nodes
kubectl get pods -A
```

### Check vLLM status
```bash
kubectl get deployment vllm -n vllm
kubectl rollout status deployment/vllm -n vllm
```

### View live logs
```bash
kubectl logs -n vllm -l app=vllm -f
```

### Check GPU utilization
```bash
rocm-smi                                    # host-level
kubectl exec -n vllm -it \
  $(kubectl get pod -n vllm -l app=vllm -o jsonpath='{.items[0].metadata.name}') \
  -- rocm-smi
```

---

## Upgrade

### Upgrade vLLM image
```bash
./upgrade.sh --image rocm/vllm-openai:v0.7.0
```

### Change model
```bash
# Edit configs/model.env first, then:
./upgrade.sh --model mistralai/Mistral-7B-Instruct-v0.3
```

### Rollback deployment
```bash
kubectl rollout undo deployment/vllm -n vllm
kubectl rollout status deployment/vllm -n vllm
```

### View rollout history
```bash
kubectl rollout history deployment/vllm -n vllm
```

---

## Scaling

### Restart vLLM (e.g., after config change)
```bash
kubectl rollout restart deployment/vllm -n vllm
```

### Scale replicas (not recommended for GPU workloads — use 1)
```bash
kubectl scale deployment vllm --replicas=1 -n vllm
```

---

## Backup & Disaster Recovery

### Backup model cache
```bash
# Models are stored at /data/models — back up this directory
sudo tar -czf /backup/models-$(date +%Y%m%d).tar.gz /data/models
```

### Backup Kubernetes state
```bash
# k3s stores state in /var/lib/rancher/k3s
sudo cp /var/lib/rancher/k3s/server/db/etcd/snapshots/db \
  /backup/k3s-etcd-$(date +%Y%m%d).db
```

### Restore from backup
```bash
# Restore model cache
sudo tar -xzf /backup/models-<date>.tar.gz -C /

# Reinstall platform (models already cached, no re-download needed)
./install.sh
```

### Disaster recovery (full node loss)
```bash
# On new node with same hardware:
git clone <this-repo> vllm-mi300x-platform
cd vllm-mi300x-platform
# Restore model cache to /data/models
# Set HF_TOKEN in configs/model.env
./install.sh
```

---

## Monitoring

### Access Grafana
```bash
NODE_IP=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
echo "Grafana: http://${NODE_IP}:30300  (admin / $(grep GRAFANA_ADMIN_PASSWORD configs/monitoring.env | cut -d= -f2 | tr -d '"'))"
```

### Access Prometheus
```bash
kubectl port-forward -n monitoring svc/kube-prometheus-stack-prometheus 9090:9090 &
echo "Prometheus: http://localhost:9090"
```

### Key metrics to watch

| Metric | Description |
|---|---|
| `vllm:gpu_cache_usage_perc` | GPU KV cache utilization (alert > 0.95) |
| `vllm:num_requests_waiting` | Queue depth (alert > 50) |
| `vllm:e2e_request_latency_seconds` | End-to-end latency histogram |
| `vllm:generation_tokens_total` | Total tokens generated |
| `vllm:time_to_first_token_seconds` | TTFT histogram |

---

## Benchmarking

```bash
./benchmark.sh                              # default: 20 requests, concurrency 4
./benchmark.sh --requests 100 --concurrency 10 --max-tokens 200
```

---

## Uninstall

```bash
./uninstall.sh                  # remove platform, keep k3s and data
./uninstall.sh --remove-k8s     # also remove k3s
./uninstall.sh --remove-data    # also delete /data/models
./uninstall.sh --remove-k8s --remove-data   # full clean
```

---

## Useful kubectl Commands

```bash
# Get vLLM pod name
kubectl get pod -n vllm -l app=vllm -o jsonpath='{.items[0].metadata.name}'

# Shell into vLLM container
kubectl exec -n vllm -it $(kubectl get pod -n vllm -l app=vllm -o jsonpath='{.items[0].metadata.name}') -- bash

# Check resource usage
kubectl top pods -n vllm
kubectl top nodes

# Describe node (shows GPU capacity/allocatable)
kubectl describe node | grep -A5 "Capacity\|Allocatable"

# Force delete stuck pod
kubectl delete pod -n vllm -l app=vllm --force --grace-period=0
```
