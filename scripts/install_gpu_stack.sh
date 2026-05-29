#!/usr/bin/env bash
# install_gpu_stack.sh - Install cert-manager + AMD GPU Operator
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../configs/cluster.env"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
log_info()    { echo -e "${BLUE}[INFO]${NC}    $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}      $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}    $*"; }
log_error()   { echo -e "${RED}[ERROR]${NC}   $*" >&2; }

helm_retry() {
  local n=0
  until helm repo update; do
    (( n++ < 3 )) || { log_error "helm repo update failed"; exit 1; }
    log_warn "Retrying helm repo update (${n}/3)..."
    sleep 15
  done
}

install_cert_manager() {
  if helm list -n cert-manager 2>/dev/null | grep -q cert-manager; then
    log_warn "cert-manager already installed, skipping"
    return 0
  fi

  log_info "Installing cert-manager ${CERT_MANAGER_VERSION}..."
  helm repo add jetstack https://charts.jetstack.io --force-update
  helm_retry

  helm install cert-manager jetstack/cert-manager \
    --namespace cert-manager \
    --create-namespace \
    --version "${CERT_MANAGER_VERSION}" \
    --set installCRDs=true \
    --wait --timeout="${HELM_TIMEOUT}"

  log_info "Waiting for cert-manager webhooks..."
  kubectl wait --for=condition=ready pod \
    -l app.kubernetes.io/instance=cert-manager \
    -n cert-manager --timeout=300s
  log_success "cert-manager ready"
}

install_gpu_operator() {
  if helm list -n "${GPU_OPERATOR_NAMESPACE}" 2>/dev/null | grep -q gpu-operator; then
    log_warn "AMD GPU Operator already installed, skipping"
    return 0
  fi

  log_info "Installing AMD GPU Operator..."
  helm repo add rocm https://rocm.github.io/gpu-operator --force-update
  helm_retry

  helm install gpu-operator rocm/gpu-operator-charts \
    --namespace "${GPU_OPERATOR_NAMESPACE}" \
    --create-namespace \
    --set commonConfig.initContainerImage="busybox:1.36" \
    --wait --timeout="${HELM_TIMEOUT}"

  log_success "AMD GPU Operator installed"
}

wait_for_gpu_resources() {
  log_info "Waiting for AMD GPU resources to appear on node..."

  # The GPU Operator device plugin requires feature.node.kubernetes.io/amd-gpu=true
  # Node Feature Discovery sets amd-vgpu but not amd-gpu on some systems — add it manually
  local node
  node=$(kubectl get nodes -o jsonpath='{.items[0].metadata.name}')
  if ! kubectl get node "${node}" --show-labels | grep -q "amd-gpu=true"; then
    log_info "Adding amd-gpu label to trigger device plugin..."
    kubectl label node "${node}" feature.node.kubernetes.io/amd-gpu=true --overwrite
  fi

  local i=0
  until kubectl get nodes -o json | \
      jq -e '.items[].status.capacity | has("amd.com/gpu")' &>/dev/null; do
    (( i++ < 18 )) || {
      log_warn "GPU resources not visible after 3 minutes"
      return 0
    }
    sleep 10
  done
  local gpu_count
  gpu_count=$(kubectl get nodes -o json | \
    jq -r '.items[].status.capacity["amd.com/gpu"] // "0"' | \
    awk '{s+=$1} END{print s}')
  log_success "AMD GPUs visible in cluster: ${gpu_count}"
}

main() {
  log_info "=== Installing AMD GPU Stack ==="
  install_cert_manager
  install_gpu_operator
  wait_for_gpu_resources
  log_success "=== GPU stack installation complete ==="
}

main "$@"
