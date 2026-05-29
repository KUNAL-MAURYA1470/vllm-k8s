# Troubleshooting

## Quick Diagnostics

```bash
./validate.sh                                          # full check
kubectl get pods -n vllm                               # pod status
kubectl logs -n vllm -l app=vllm --tail=100           # vLLM logs
kubectl describe pod -n vllm -l app=vllm              # events
kubectl get events -n vllm --sort-by='.lastTimestamp' # recent events
```

---

## vLLM Pod Issues

### Pod stuck in `Pending`

```bash
kubectl describe pod -n vllm -l app=vllm
```

**Cause: No GPU resources**
```
0/1 nodes are schedulable: Insufficient amd.com/gpu
```
Fix:
```bash
# Check GPU operator is running
kubectl get pods -n kube-amd-gpu
# Check node has GPU capacity
kubectl get nodes -o json | jq '.items[].status.capacity'
# GPU operator may need a few minutes after install
```

**Cause: PVC not bound**
```bash
kubectl get pvc -n vllm
# If Pending, check storage
kubectl describe pvc vllm-models-pvc -n vllm
sudo ls -la /data/models
```

### Pod in `CrashLoopBackOff`

```bash
kubectl logs -n vllm -l app=vllm --previous
```

**HuggingFace auth error:**
```
huggingface_hub.errors.GatedRepoError: 401
```
Fix: Set `HF_TOKEN` in `configs/model.env` and redeploy:
```bash
kubectl create secret generic hf-token --from-literal=token="hf_..." -n vllm --dry-run=client -o yaml | kubectl apply -f -
kubectl rollout restart deployment/vllm -n vllm
```

**Out of GPU memory:**
```
torch.cuda.OutOfMemoryError
```
Fix: Reduce `GPU_MEMORY_UTILIZATION` or `MAX_MODEL_LEN` in `configs/model.env`, then:
```bash
./upgrade.sh
```

**ROCm device not found:**
```
RuntimeError: No ROCm GPUs are available
```
Fix:
```bash
# Verify host ROCm
rocm-smi
ls /dev/kfd /dev/dri/render*
# Verify pod can see devices
kubectl exec -n vllm -it $(kubectl get pod -n vllm -l app=vllm -o name) -- rocm-smi
```

### Pod `Running` but API returns 503

Model is still loading. Check:
```bash
kubectl logs -n vllm -l app=vllm -f | grep -E "Loading|Loaded|ERROR"
```
Wait for: `INFO: Application startup complete.`

---

## GPU / ROCm Issues

### `amd.com/gpu` not appearing on node

```bash
# Check GPU operator pods
kubectl get pods -n kube-amd-gpu -o wide

# Check device plugin logs
kubectl logs -n kube-amd-gpu -l app.kubernetes.io/name=device-plugin

# Verify host devices
ls /dev/kfd
ls /dev/dri/render*
```

If `/dev/kfd` is missing, ROCm driver is not installed or not loaded:
```bash
sudo modprobe amdgpu
lsmod | grep amdgpu
```

### `rocm-smi` shows no GPUs

```bash
sudo dmesg | grep -i amdgpu
lspci | grep -i amd
```

---

## Kubernetes Issues

### `kubectl` not working after install

```bash
export KUBECONFIG="${HOME}/.kube/config"
# Or:
sudo k3s kubectl get nodes
```

### k3s service not starting

```bash
sudo systemctl status k3s
sudo journalctl -u k3s -n 50
```

### Helm repo update fails

```bash
# Check DNS
curl -I https://charts.jetstack.io
# Force update
helm repo update --fail-on-repo-update-fail
```

---

## Monitoring Issues

### Grafana not accessible

```bash
kubectl get pods -n monitoring -l app.kubernetes.io/name=grafana
kubectl port-forward -n monitoring svc/kube-prometheus-stack-grafana 3000:80
# Then open http://localhost:3000  admin / admin123
```

### Prometheus not scraping vLLM

```bash
# Check vLLM metrics endpoint
NODE_IP=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
curl http://${NODE_IP}:30800/metrics | head -20

# Check Prometheus targets
kubectl port-forward -n monitoring svc/kube-prometheus-stack-prometheus 9090:9090
# Open http://localhost:9090/targets
```

---

## Ingress Issues

### `vllm.local` not resolving

```bash
# Check /etc/hosts
grep vllm.local /etc/hosts
# If missing:
NODE_IP=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
echo "${NODE_IP} vllm.local" | sudo tee -a /etc/hosts
```

### Traefik not routing

```bash
kubectl get ingress -n vllm
kubectl describe ingress vllm -n vllm
kubectl logs -n traefik -l app.kubernetes.io/name=traefik
```

---

## Full Reset

If something is badly broken:
```bash
./uninstall.sh --remove-k8s
# Fix the underlying issue
./install.sh
```
