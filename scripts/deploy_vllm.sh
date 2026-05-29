#!/usr/bin/env bash
# deploy_vllm.sh - Deploy vLLM inference server on Kubernetes
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../configs/cluster.env"
source "${SCRIPT_DIR}/../configs/model.env"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
log_info()    { echo -e "${BLUE}[INFO]${NC}    $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}      $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}    $*"; }
log_error()   { echo -e "${RED}[ERROR]${NC}   $*" >&2; }

ensure_namespace() {
  kubectl create namespace "${NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -
}

create_hf_secret() {
  if [[ -z "${HF_TOKEN}" ]]; then
    log_warn "HF_TOKEN not set - required for gated models like Llama"
    log_warn "Set HF_TOKEN in configs/model.env and re-run"
    return 0
  fi

  kubectl create secret generic hf-token \
    --from-literal=token="${HF_TOKEN}" \
    --namespace "${NAMESPACE}" \
    --dry-run=client -o yaml | kubectl apply -f -
  log_success "HuggingFace token secret created"
}

apply_manifests() {
  log_info "Applying Kubernetes manifests..."
  local k8s_dir="${SCRIPT_DIR}/../kubernetes"

  # Export all vars needed by manifests
  export NAMESPACE MODEL_ID VLLM_IMAGE VLLM_PORT TENSOR_PARALLEL_SIZE \
         GPU_MEMORY_UTILIZATION MAX_MODEL_LEN MAX_NUM_SEQS DTYPE \
         GPU_COUNT CPU_REQUEST CPU_LIMIT MEMORY_REQUEST MEMORY_LIMIT \
         STORAGE_SIZE STORAGE_PATH INGRESS_HOST

  # List of vars to substitute (prevents envsubst from clearing unset vars)
  local vars
  vars='$NAMESPACE,$MODEL_ID,$VLLM_IMAGE,$VLLM_PORT,$TENSOR_PARALLEL_SIZE,$GPU_MEMORY_UTILIZATION,$MAX_MODEL_LEN,$MAX_NUM_SEQS,$DTYPE,$GPU_COUNT,$CPU_REQUEST,$CPU_LIMIT,$MEMORY_REQUEST,$MEMORY_LIMIT,$STORAGE_SIZE,$STORAGE_PATH,$INGRESS_HOST'

  for manifest in namespace.yaml pvc.yaml configmap.yaml deployment.yaml service.yaml ingress.yaml; do
    if [[ -f "${k8s_dir}/${manifest}" ]]; then
      envsubst "${vars}" < "${k8s_dir}/${manifest}" | kubectl apply -f -
      log_info "Applied: ${manifest}"
    fi
  done
}

wait_for_vllm() {
  log_info "Waiting for vLLM pod to be Running (model download may take 10-30 min)..."
  log_info "Monitor progress: kubectl logs -n ${NAMESPACE} -l app=vllm -f"

  kubectl wait deployment/vllm \
    --for=condition=available \
    --namespace "${NAMESPACE}" \
    --timeout="${POD_READY_TIMEOUT}s" || {
    log_error "vLLM deployment not ready within ${POD_READY_TIMEOUT}s"
    log_info "Check logs: kubectl logs -n ${NAMESPACE} -l app=vllm --tail=50"
    exit 1
  }
  log_success "vLLM deployment is available"
}

main() {
  log_info "=== Deploying vLLM (${MODEL_ID}) ==="
  ensure_namespace
  create_hf_secret
  apply_manifests
  wait_for_vllm
  log_success "=== vLLM deployment complete ==="
  log_info "API endpoint: http://<NODE_IP>:${VLLM_PORT}/v1"
}

main "$@"
