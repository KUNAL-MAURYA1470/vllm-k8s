#!/usr/bin/env bash
# install.sh - One-command vLLM MI300X deployment
# Usage: ./install.sh [--skip-monitoring] [--skip-gpu-wait]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export SCRIPT_DIR

# ── Load configs ──────────────────────────────────────────────────────────────
source "${SCRIPT_DIR}/configs/cluster.env"
source "${SCRIPT_DIR}/configs/model.env"
source "${SCRIPT_DIR}/configs/monitoring.env"

# ── Colors & logging ──────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; CYAN='\033[0;36m'; BOLD='\033[1m'; NC='\033[0m'

log_step()    { echo -e "\n${BOLD}${CYAN}━━━ Step $1: $2 ━━━${NC}"; }
log_info()    { echo -e "${BLUE}[INFO]${NC}    $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}      $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}    $*"; }
log_error()   { echo -e "${RED}[ERROR]${NC}   $*" >&2; }

# ── Flags ─────────────────────────────────────────────────────────────────────
SKIP_MONITORING=false
SKIP_GPU_WAIT=false
for arg in "$@"; do
  case $arg in
    --skip-monitoring) SKIP_MONITORING=true ;;
    --skip-gpu-wait)   SKIP_GPU_WAIT=true ;;
    --help|-h)
      echo "Usage: $0 [--skip-monitoring] [--skip-gpu-wait]"
      exit 0 ;;
  esac
done

# ── Rollback ──────────────────────────────────────────────────────────────────
ROLLBACK_STEPS=()
register_rollback() { ROLLBACK_STEPS+=("$1"); }

rollback() {
  log_warn "Installation failed. Running rollback..."
  for (( i=${#ROLLBACK_STEPS[@]}-1; i>=0; i-- )); do
    log_info "Rollback: ${ROLLBACK_STEPS[$i]}"
    eval "${ROLLBACK_STEPS[$i]}" 2>/dev/null || true
  done
  log_warn "Rollback complete. Check logs above for root cause."
}
trap rollback ERR

# ── Helpers ───────────────────────────────────────────────────────────────────
run_script() {
  local script="${SCRIPT_DIR}/scripts/$1"
  [[ -x "${script}" ]] || chmod +x "${script}"
  bash "${script}"
}

get_node_ip() {
  kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}' 2>/dev/null
}

# ── Main installation flow ────────────────────────────────────────────────────
main() {
  echo -e "${BOLD}${GREEN}"
  echo "╔══════════════════════════════════════════════════════╗"
  echo "║     vLLM MI300X Platform - One-Command Installer     ║"
  echo "╚══════════════════════════════════════════════════════╝"
  echo -e "${NC}"
  log_info "Model:   ${MODEL_ID}"
  log_info "Image:   ${VLLM_IMAGE}"
  log_info "Storage: ${STORAGE_PATH} (${STORAGE_SIZE})"
  echo ""

  # ── Step 1: Validate OS ────────────────────────────────────────────────────
  log_step 1 "Validate OS"
  source /etc/os-release
  [[ "$ID" == "ubuntu" ]] || { log_error "Ubuntu required, got: $ID"; exit 1; }
  log_success "Ubuntu ${VERSION_ID} detected"
  log_success "Ubuntu ${VERSION_ID} detected"

  # ── Step 2: Install dependencies ──────────────────────────────────────────
  log_step 2 "Install Dependencies"
  run_script install_prereqs.sh
  register_rollback "true"  # prereqs are safe to leave

  # ── Step 3: Install Kubernetes ────────────────────────────────────────────
  log_step 3 "Install Kubernetes (k3s)"
  run_script install_k8s.sh
  register_rollback "/usr/local/bin/k3s-uninstall.sh 2>/dev/null || true"
  export KUBECONFIG="/root/.kube/config"

  # ── Step 4: Install Helm ──────────────────────────────────────────────────
  log_step 4 "Install Helm"
  run_script install_helm.sh

  # ── Step 5: Install Ingress Controller ────────────────────────────────────
  log_step 5 "Install Ingress Controller (Traefik)"
  run_script deploy_ingress.sh
  register_rollback "helm uninstall traefik -n traefik 2>/dev/null || true"

  # ── Step 6: Install AMD GPU Support ───────────────────────────────────────
  log_step 6 "Install AMD GPU Support"
  run_script install_gpu_stack.sh
  register_rollback "helm uninstall gpu-operator -n ${GPU_OPERATOR_NAMESPACE} 2>/dev/null || true"
  register_rollback "helm uninstall cert-manager -n cert-manager 2>/dev/null || true"

  # ── Step 7: Validate ROCm ─────────────────────────────────────────────────
  log_step 7 "Validate ROCm"
  if [[ "${SKIP_GPU_WAIT}" == "true" ]]; then
    log_warn "Skipping GPU wait (--skip-gpu-wait)"
  else
    run_script validate_gpu.sh || log_warn "GPU validation had warnings - continuing"
  fi

  # ── Step 8: Create Namespace ──────────────────────────────────────────────
  log_step 8 "Create Namespace"
  kubectl create namespace "${NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -
  log_success "Namespace '${NAMESPACE}' ready"

  # ── Step 9: Create Storage ────────────────────────────────────────────────
  log_step 9 "Create Storage"
  run_script deploy_model.sh

  # ── Step 10: Deploy Monitoring ────────────────────────────────────────────
  log_step 10 "Deploy Monitoring"
  if [[ "${SKIP_MONITORING}" == "true" ]]; then
    log_warn "Skipping monitoring (--skip-monitoring)"
  else
    run_script install_monitoring.sh
    register_rollback "helm uninstall kube-prometheus-stack -n ${MONITORING_NAMESPACE} 2>/dev/null || true"
  fi

  # ── Step 11: Deploy vLLM ──────────────────────────────────────────────────
  log_step 11 "Deploy vLLM"
  run_script deploy_vllm.sh
  register_rollback "kubectl delete deployment vllm -n ${NAMESPACE} 2>/dev/null || true"

  # ── Step 12: Wait for Readiness ───────────────────────────────────────────
  log_step 12 "Wait for vLLM Readiness"
  log_info "Waiting up to ${POD_READY_TIMEOUT}s (model download included)..."
  kubectl wait deployment/vllm \
    --for=condition=available \
    --namespace "${NAMESPACE}" \
    --timeout="${POD_READY_TIMEOUT}s"
  log_success "vLLM is ready"

  # ── Step 13: Run Health Checks ────────────────────────────────────────────
  log_step 13 "Run Health Checks"
  run_script validate_cluster.sh
  run_script validate_vllm.sh

  # ── Step 14: Sample Inference ─────────────────────────────────────────────
  log_step 14 "Sample Inference"
  local node_ip
  node_ip=$(get_node_ip)
  local endpoint="http://${node_ip}:30800"

  local response
  response=$(curl -sf --max-time 30 \
    -H "Content-Type: application/json" \
    -d "{\"model\":\"${MODEL_ID}\",\"messages\":[{\"role\":\"user\",\"content\":\"Say hello!\"}],\"max_tokens\":20}" \
    "${endpoint}/v1/chat/completions" 2>/dev/null || echo "")

  if echo "${response}" | jq -e '.choices[0].message.content' &>/dev/null; then
    local reply
    reply=$(echo "${response}" | jq -r '.choices[0].message.content')
    log_success "Inference: \"${reply}\""
  else
    log_warn "Sample inference failed - API may still be warming up"
  fi

  # ── Step 15: Print Endpoint URL ───────────────────────────────────────────
  log_step 15 "Deployment Complete"

  # Update /etc/hosts for ingress
  if ! grep -q "${INGRESS_HOST}" /etc/hosts 2>/dev/null; then
    echo "${node_ip} ${INGRESS_HOST}" >> /etc/hosts
    log_info "Added ${INGRESS_HOST} to /etc/hosts"
  fi

  echo ""
  echo -e "${BOLD}${GREEN}╔══════════════════════════════════════════════════════╗${NC}"
  echo -e "${BOLD}${GREEN}║              🚀 Deployment Successful!               ║${NC}"
  echo -e "${BOLD}${GREEN}╚══════════════════════════════════════════════════════╝${NC}"
  echo ""
  echo -e "${BOLD}Endpoints:${NC}"
  echo -e "  OpenAI API:  ${CYAN}http://${node_ip}:30800/v1${NC}"
  echo -e "  API Docs:    ${CYAN}http://${node_ip}:30800/docs${NC}"
  echo -e "  Ingress:     ${CYAN}http://${INGRESS_HOST}/v1${NC}  (via Traefik)"
  if [[ "${SKIP_MONITORING}" == "false" ]]; then
    echo -e "  Grafana:     ${CYAN}http://${node_ip}:30300${NC}  (admin / ${GRAFANA_ADMIN_PASSWORD})"
  fi
  echo ""
  echo -e "${BOLD}Quick test:${NC}"
  echo -e "  curl http://${node_ip}:30800/v1/models"
  echo -e "  curl http://${node_ip}:30800/v1/chat/completions \\"
  echo -e "    -H 'Content-Type: application/json' \\"
  echo -e "    -d '{\"model\":\"${MODEL_ID}\",\"messages\":[{\"role\":\"user\",\"content\":\"Hello!\"}],\"max_tokens\":50}'"
  echo ""
  echo -e "${BOLD}Benchmark:${NC}  ./benchmark.sh"
  echo -e "${BOLD}Validate:${NC}   ./validate.sh"
  echo -e "${BOLD}Uninstall:${NC}  ./uninstall.sh"
  echo ""
}

main "$@"
