#!/usr/bin/env bash
# validate_gpu.sh - Validate AMD GPU / ROCm availability
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../configs/cluster.env"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
PASS=0; FAIL=0

log_info()  { echo -e "${BLUE}[INFO]${NC}    $*"; }
pass()      { echo -e "${GREEN}[PASS]${NC}    $*"; (( PASS++ )); }
fail()      { echo -e "${RED}[FAIL]${NC}    $*"; (( FAIL++ )); }
warn()      { echo -e "${YELLOW}[WARN]${NC}    $*"; }

check_rocm_smi() {
  if command -v rocm-smi &>/dev/null; then
    pass "rocm-smi available"
    log_info "GPU list:"
    rocm-smi --showproductname 2>/dev/null || rocm-smi 2>/dev/null | head -20
  else
    fail "rocm-smi not found (ROCm not installed on host)"
  fi
}

check_rocminfo() {
  if command -v rocminfo &>/dev/null; then
    local gpu_count
    gpu_count=$(rocminfo 2>/dev/null | grep -c "Device Type.*GPU" || echo 0)
    (( gpu_count > 0 )) && pass "rocminfo: ${gpu_count} GPU(s) detected" || \
      fail "rocminfo: no GPUs detected"
  else
    warn "rocminfo not found"
  fi
}

check_render_devices() {
  local render_count
  render_count=$(ls /dev/dri/render* 2>/dev/null | wc -l)
  if (( render_count > 0 )); then
    pass "DRI render devices: ${render_count}"
  else
    fail "No /dev/dri/render* devices found"
  fi
}

check_kfd() {
  [[ -c /dev/kfd ]] && pass "/dev/kfd present" || fail "/dev/kfd not found"
}

check_k8s_gpu_resources() {
  local gpu_capacity
  gpu_capacity=$(kubectl get nodes -o json 2>/dev/null | \
    jq -r '.items[].status.capacity["amd.com/gpu"] // "0"' | \
    awk '{s+=$1} END{print s+0}')
  (( gpu_capacity > 0 )) && pass "Kubernetes GPU capacity: ${gpu_capacity}" || \
    fail "No amd.com/gpu resources in Kubernetes (GPU Operator may still be initializing)"
}

check_gpu_operator_pods() {
  local running
  running=$(kubectl get pods -n "${GPU_OPERATOR_NAMESPACE}" --no-headers 2>/dev/null | \
    grep -c "Running" || echo 0)
  (( running > 0 )) && pass "GPU Operator pods running: ${running}" || \
    fail "No GPU Operator pods running in ${GPU_OPERATOR_NAMESPACE}"
}

summary() {
  echo ""
  echo "================================"
  echo "GPU Validation: PASS=${PASS} FAIL=${FAIL}"
  echo "================================"
  (( FAIL == 0 )) && return 0 || return 1
}

main() {
  log_info "=== GPU / ROCm Validation ==="
  check_render_devices
  check_kfd
  check_rocm_smi
  check_rocminfo
  check_gpu_operator_pods
  check_k8s_gpu_resources
  summary
}

main "$@"
