#!/usr/bin/env bash
# uninstall.sh - Remove vLLM MI300X platform
# Usage: ./uninstall.sh [--remove-k8s] [--remove-data]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/configs/cluster.env"
source "${SCRIPT_DIR}/configs/model.env"
source "${SCRIPT_DIR}/configs/monitoring.env"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
log_info()    { echo -e "${BLUE}[INFO]${NC}    $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}      $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}    $*"; }

REMOVE_K8S=false
REMOVE_DATA=false
for arg in "$@"; do
  case $arg in
    --remove-k8s)  REMOVE_K8S=true ;;
    --remove-data) REMOVE_DATA=true ;;
    --help|-h)
      echo "Usage: $0 [--remove-k8s] [--remove-data]"
      echo "  --remove-k8s   Also uninstall k3s cluster"
      echo "  --remove-data  Also delete model data at ${STORAGE_PATH}"
      exit 0 ;;
  esac
done

confirm() {
  read -rp "$(echo -e "${YELLOW}$1 [y/N]: ${NC}")" ans
  [[ "${ans,,}" == "y" ]]
}

main() {
  log_warn "This will remove the vLLM MI300X platform."
  confirm "Continue?" || { log_info "Aborted."; exit 0; }

  # Remove vLLM deployment
  log_info "Removing vLLM deployment..."
  kubectl delete deployment,service,ingress,configmap,pvc,secret \
    -n "${NAMESPACE}" --all --ignore-not-found=true 2>/dev/null || true
  kubectl delete namespace "${NAMESPACE}" --ignore-not-found=true 2>/dev/null || true
  log_success "vLLM removed"

  # Remove monitoring
  log_info "Removing monitoring stack..."
  helm uninstall kube-prometheus-stack -n "${MONITORING_NAMESPACE}" 2>/dev/null || true
  kubectl delete namespace "${MONITORING_NAMESPACE}" --ignore-not-found=true 2>/dev/null || true
  log_success "Monitoring removed"

  # Remove ingress
  log_info "Removing Traefik ingress..."
  helm uninstall traefik -n traefik 2>/dev/null || true
  kubectl delete namespace traefik --ignore-not-found=true 2>/dev/null || true
  log_success "Ingress removed"

  # Remove GPU operator
  log_info "Removing AMD GPU Operator..."
  helm uninstall gpu-operator -n "${GPU_OPERATOR_NAMESPACE}" 2>/dev/null || true
  helm uninstall cert-manager -n cert-manager 2>/dev/null || true
  kubectl delete namespace "${GPU_OPERATOR_NAMESPACE}" cert-manager --ignore-not-found=true 2>/dev/null || true
  log_success "GPU Operator removed"

  # Remove PV
  kubectl delete pv vllm-models-pv --ignore-not-found=true 2>/dev/null || true

  # Remove /etc/hosts entry
  sed -i "/${INGRESS_HOST}/d" /etc/hosts 2>/dev/null || true

  # Optional: remove k3s
  if [[ "${REMOVE_K8S}" == "true" ]]; then
    log_warn "Uninstalling k3s..."
    /usr/local/bin/k3s-uninstall.sh 2>/dev/null || true
    log_success "k3s uninstalled"
  fi

  # Optional: remove model data
  if [[ "${REMOVE_DATA}" == "true" ]]; then
    confirm "Delete model data at ${STORAGE_PATH}? This cannot be undone." && {
      sudo rm -rf "${STORAGE_PATH}"
      log_success "Model data deleted"
    } || log_info "Model data preserved"
  fi

  log_success "Uninstall complete"
}

main "$@"
