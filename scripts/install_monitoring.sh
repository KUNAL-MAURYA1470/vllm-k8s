#!/usr/bin/env bash
# install_monitoring.sh - Deploy kube-prometheus-stack (Prometheus + Grafana)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../configs/cluster.env"
source "${SCRIPT_DIR}/../configs/monitoring.env"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
log_info()    { echo -e "${BLUE}[INFO]${NC}    $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}      $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}    $*"; }
log_error()   { echo -e "${RED}[ERROR]${NC}   $*" >&2; }

main() {
  log_info "=== Installing Monitoring Stack ==="

  if helm list -n "${MONITORING_NAMESPACE}" 2>/dev/null | grep -q kube-prometheus; then
    log_warn "Monitoring already installed, skipping"
    return 0
  fi

  helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update
  helm repo update

  kubectl create namespace "${MONITORING_NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -

  helm install kube-prometheus-stack prometheus-community/kube-prometheus-stack \
    --namespace "${MONITORING_NAMESPACE}" \
    --version "${KUBE_PROM_VERSION}" \
    --values "${SCRIPT_DIR}/../monitoring/prometheus-values.yaml" \
    --set grafana.adminPassword="${GRAFANA_ADMIN_PASSWORD}" \
    --wait --timeout="${HELM_TIMEOUT}"

  # Import vLLM Grafana dashboard
  log_info "Importing vLLM Grafana dashboard..."
  local grafana_pod
  grafana_pod=$(kubectl get pods -n "${MONITORING_NAMESPACE}" \
    -l app.kubernetes.io/name=grafana -o jsonpath='{.items[0].metadata.name}')

  kubectl cp "${SCRIPT_DIR}/../monitoring/grafana-dashboard.json" \
    "${MONITORING_NAMESPACE}/${grafana_pod}:/tmp/vllm-dashboard.json" 2>/dev/null || \
    log_warn "Dashboard copy skipped (pod not ready yet)"

  log_success "=== Monitoring stack installed ==="
  log_info "Grafana: kubectl port-forward -n ${MONITORING_NAMESPACE} svc/kube-prometheus-stack-grafana 3000:80"
  log_info "Prometheus: kubectl port-forward -n ${MONITORING_NAMESPACE} svc/kube-prometheus-stack-prometheus 9090:9090"
}

main "$@"
