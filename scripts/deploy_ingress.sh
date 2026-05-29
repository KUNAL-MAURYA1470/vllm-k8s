#!/usr/bin/env bash
# deploy_ingress.sh - Install Traefik ingress controller via Helm
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../configs/cluster.env"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
log_info()    { echo -e "${BLUE}[INFO]${NC}    $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}      $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}    $*"; }

main() {
  log_info "=== Deploying Ingress Controller (Traefik) ==="

  if helm list -n traefik 2>/dev/null | grep -q traefik; then
    log_warn "Traefik already installed, skipping"
    return 0
  fi

  helm repo add traefik https://helm.traefik.io/traefik --force-update
  helm repo update

  kubectl create namespace traefik --dry-run=client -o yaml | kubectl apply -f -

  helm install traefik traefik/traefik \
    --namespace traefik \
    --set service.type=NodePort \
    --set ports.web.nodePort=30080 \
    --set ports.websecure.nodePort=30443 \
    --set ingressClass.enabled=true \
    --set ingressClass.isDefaultClass=true \
    --wait --timeout="${HELM_TIMEOUT}"

  log_success "Traefik ingress controller deployed"
  log_info "HTTP:  NodePort 30080"
  log_info "HTTPS: NodePort 30443"
  log_info "Add to /etc/hosts: <NODE_IP> ${INGRESS_HOST}"
  log_success "=== Ingress deployment complete ==="
}

main "$@"
