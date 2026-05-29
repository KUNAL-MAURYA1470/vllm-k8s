#!/usr/bin/env bash
# validate_cluster.sh - Validate Kubernetes cluster health
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../configs/cluster.env"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
PASS=0; FAIL=0

log_info()  { echo -e "${BLUE}[INFO]${NC}    $*"; }
pass()      { echo -e "${GREEN}[PASS]${NC}    $*"; (( PASS++ )); }
fail()      { echo -e "${RED}[FAIL]${NC}    $*"; (( FAIL++ )); }
warn()      { echo -e "${YELLOW}[WARN]${NC}    $*"; }

check_kubectl() {
  command -v kubectl &>/dev/null && pass "kubectl available" || fail "kubectl not found"
}

check_cluster_info() {
  kubectl cluster-info &>/dev/null && pass "Cluster API reachable" || fail "Cluster API unreachable"
}

check_nodes() {
  local ready
  ready=$(kubectl get nodes --no-headers 2>/dev/null | grep -c " Ready" || echo 0)
  (( ready > 0 )) && pass "Nodes ready: ${ready}" || fail "No ready nodes"
}

check_system_pods() {
  local not_running
  not_running=$(kubectl get pods -n kube-system --no-headers 2>/dev/null | \
    grep -v "Running\|Completed" | wc -l)
  (( not_running == 0 )) && pass "All kube-system pods healthy" || \
    warn "kube-system pods not running: ${not_running}"
}

check_namespaces() {
  kubectl get namespace "${NAMESPACE}" &>/dev/null && \
    pass "Namespace '${NAMESPACE}' exists" || fail "Namespace '${NAMESPACE}' missing"
}

check_storage() {
  local pvcs
  pvcs=$(kubectl get pvc -n "${NAMESPACE}" --no-headers 2>/dev/null | grep -c "Bound" || echo 0)
  (( pvcs > 0 )) && pass "PVCs bound: ${pvcs}" || warn "No bound PVCs in ${NAMESPACE}"
}

summary() {
  echo ""
  echo "================================"
  echo "Cluster Validation: PASS=${PASS} FAIL=${FAIL}"
  echo "================================"
  (( FAIL == 0 )) && return 0 || return 1
}

main() {
  log_info "=== Cluster Validation ==="
  check_kubectl
  check_cluster_info
  check_nodes
  check_system_pods
  check_namespaces
  check_storage
  summary
}

main "$@"
