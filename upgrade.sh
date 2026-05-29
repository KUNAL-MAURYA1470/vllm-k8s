#!/usr/bin/env bash
# upgrade.sh - Upgrade vLLM image or change model
# Usage: ./upgrade.sh [--image <image>] [--model <model_id>]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/configs/cluster.env"
source "${SCRIPT_DIR}/configs/model.env"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
log_info()    { echo -e "${BLUE}[INFO]${NC}    $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}      $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}    $*"; }

NEW_IMAGE=""
NEW_MODEL=""
for arg in "$@"; do
  case $arg in
    --image) shift; NEW_IMAGE="$1" ;;
    --model) shift; NEW_MODEL="$1" ;;
    --help|-h)
      echo "Usage: $0 [--image <image>] [--model <model_id>]"
      echo "  --image  Override vLLM container image"
      echo "  --model  Override model ID (also update configs/model.env)"
      exit 0 ;;
  esac
done

main() {
  log_info "=== Upgrading vLLM Platform ==="

  local image="${NEW_IMAGE:-${VLLM_IMAGE}}"
  local model="${NEW_MODEL:-${MODEL_ID}}"

  log_info "Image: ${image}"
  log_info "Model: ${model}"

  # Update configmap if model changed
  if [[ "${model}" != "${MODEL_ID}" ]]; then
    log_info "Updating model ConfigMap..."
    kubectl patch configmap vllm-config -n "${NAMESPACE}" \
      --type=merge \
      -p "{\"data\":{\"MODEL_ID\":\"${model}\"}}"
    log_success "ConfigMap updated"
  fi

  # Rolling update deployment
  log_info "Updating deployment image..."
  kubectl set image deployment/vllm \
    vllm="${image}" \
    -n "${NAMESPACE}"

  log_info "Waiting for rollout..."
  kubectl rollout status deployment/vllm \
    -n "${NAMESPACE}" \
    --timeout="${POD_READY_TIMEOUT}s"

  log_success "=== Upgrade complete ==="
  log_info "Validate: ./validate.sh"
}

main "$@"
