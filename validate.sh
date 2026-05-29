#!/usr/bin/env bash
# validate.sh - Run all validation checks
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; BOLD='\033[1m'; NC='\033[0m'
log_info()    { echo -e "${BLUE}[INFO]${NC}    $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}      $*"; }
log_error()   { echo -e "${RED}[ERROR]${NC}   $*" >&2; }

run_check() {
  local name="$1"
  local script="${SCRIPT_DIR}/scripts/$2"
  echo -e "\n${BOLD}── ${name} ──${NC}"
  if bash "${script}"; then
    log_success "${name}: PASSED"
    return 0
  else
    log_error "${name}: FAILED"
    return 1
  fi
}

main() {
  echo -e "${BOLD}=== vLLM MI300X Platform Validation ===${NC}\n"
  local failed=0

  run_check "Cluster"  validate_cluster.sh || (( failed++ ))
  run_check "GPU/ROCm" validate_gpu.sh     || (( failed++ ))
  run_check "vLLM API" validate_vllm.sh    || (( failed++ ))

  echo ""
  if (( failed == 0 )); then
    echo -e "${GREEN}${BOLD}All checks passed ✓${NC}"
  else
    echo -e "${RED}${BOLD}${failed} check(s) failed ✗${NC}"
    exit 1
  fi
}

main "$@"
