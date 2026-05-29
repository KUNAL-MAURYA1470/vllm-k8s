#!/usr/bin/env bash
# install_k8s.sh - Install k3s single-node Kubernetes cluster
# k3s chosen: single binary, built-in containerd, no swap requirement,
# automatic kubeconfig, proven GPU workload support.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../configs/cluster.env"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
log_info()    { echo -e "${BLUE}[INFO]${NC}    $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}      $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}    $*"; }
log_error()   { echo -e "${RED}[ERROR]${NC}   $*" >&2; }

install_k3s() {
  if command -v k3s &>/dev/null && k3s kubectl get nodes &>/dev/null 2>&1; then
    log_warn "k3s already running, skipping install"
    return 0
  fi

  log_info "Installing k3s ${K3S_VERSION}..."
  # Disable traefik default install; we'll configure it separately
  # --disable=servicelb keeps MetalLB option open
  # --write-kubeconfig-mode=644 allows non-root kubectl
  curl -sfL https://get.k3s.io | \
    INSTALL_K3S_VERSION="${K3S_VERSION}" \
    INSTALL_K3S_EXEC="server \
      --disable=traefik \
      --write-kubeconfig-mode=644 \
      --kube-apiserver-arg=feature-gates=DevicePluginAPI=true \
      --kubelet-arg=max-pods=110" \
    sh -

  log_success "k3s installed"
}

wait_for_node() {
  log_info "Waiting for node to be Ready..."
  local i=0
  until kubectl get nodes 2>/dev/null | grep -q " Ready"; do
    (( i++ < 30 )) || { log_error "Node not ready after 5 minutes"; exit 1; }
    sleep 10
  done
  log_success "Node is Ready"
}

setup_kubeconfig() {
  log_info "Setting up kubeconfig..."
  mkdir -p /root/.kube
  cp /etc/rancher/k3s/k3s.yaml /root/.kube/config
  chmod 600 /root/.kube/config
  export KUBECONFIG="/root/.kube/config"

  if ! grep -q "KUBECONFIG" /root/.bashrc 2>/dev/null; then
    echo 'export KUBECONFIG="/root/.kube/config"' >> /root/.bashrc
  fi
  log_success "kubeconfig configured: /root/.kube/config"
}

verify_cluster() {
  log_info "Verifying cluster..."
  kubectl cluster-info
  kubectl get nodes -o wide
  log_success "Cluster verified"
}

main() {
  log_info "=== Installing Kubernetes (k3s) ==="
  install_k3s
  setup_kubeconfig
  wait_for_node
  verify_cluster
  log_success "=== Kubernetes installation complete ==="
}

main "$@"
