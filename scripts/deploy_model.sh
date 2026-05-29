#!/usr/bin/env bash
# deploy_model.sh - Ensure model storage is ready and pre-warm model cache
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../configs/cluster.env"
source "${SCRIPT_DIR}/../configs/model.env"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
log_info()    { echo -e "${BLUE}[INFO]${NC}    $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}      $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}    $*"; }

main() {
  log_info "=== Preparing Model Storage ==="

  # Create host path for model cache
  mkdir -p "${STORAGE_PATH}"
  chmod 777 "${STORAGE_PATH}"
  log_success "Model storage directory: ${STORAGE_PATH}"

  # Check if model already cached
  if [[ -d "${STORAGE_PATH}/models--$(echo "${MODEL_ID}" | tr '/' '--')" ]]; then
    log_success "Model cache found: ${MODEL_ID}"
    return 0
  fi

  log_info "Model will be downloaded by vLLM on first start: ${MODEL_ID}"
  log_info "Storage path: ${STORAGE_PATH}"
  log_info "Estimated size: ~15GB for Qwen2.5-7B"

  if [[ -z "${HF_TOKEN}" ]]; then
    log_info "HF_TOKEN not set - Qwen models are public, no token required"
  fi

  log_success "=== Model storage ready ==="
}

main "$@"
