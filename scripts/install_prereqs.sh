#!/usr/bin/env bash
# install_prereqs.sh - Install system prerequisites
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../configs/cluster.env"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
log_info()    { echo -e "${BLUE}[INFO]${NC}    $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}      $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}    $*"; }
log_error()   { echo -e "${RED}[ERROR]${NC}   $*" >&2; }

check_os() {
  log_info "Checking OS..."
  [[ -f /etc/os-release ]] || { log_error "Cannot detect OS"; exit 1; }
  source /etc/os-release
  [[ "$ID" == "ubuntu" ]] || { log_error "Ubuntu required, got: $ID"; exit 1; }
  [[ "${VERSION_ID}" == "22.04" || "${VERSION_ID}" == "24.04" ]] || \
    log_warn "Tested on Ubuntu 22.04/24.04, detected: ${VERSION_ID}"
  log_success "OS: Ubuntu ${VERSION_ID}"
}

check_hardware() {
  log_info "Checking hardware..."
  local mem_gb
  mem_gb=$(awk '/MemTotal/{printf "%d", $2/1024/1024}' /proc/meminfo)
  (( mem_gb >= 32 )) || log_warn "Recommended 32GB+ RAM, detected: ${mem_gb}GB"

  local disk_gb
  disk_gb=$(df / --output=avail -BG | tail -1 | tr -d 'G ')
  (( disk_gb >= 100 )) || log_warn "Recommended 100GB+ free disk, detected: ${disk_gb}GB"

  if lspci 2>/dev/null | grep -qi "AMD.*Instinct\|MI300"; then
    log_success "AMD Instinct GPU detected"
  else
    log_warn "AMD Instinct GPU not detected via lspci (may still be present)"
  fi
}

wait_apt() {
  local i=0
  while fuser /var/lib/dpkg/lock-frontend /var/lib/apt/lists/lock &>/dev/null; do
    (( i++ < 30 )) || { log_error "APT lock timeout"; exit 1; }
    log_info "Waiting for APT lock... (${i}/30)"
    sleep 10
  done
}

install_packages() {
  log_info "Installing system packages..."
  wait_apt
  apt-get update -qq
  apt-get install -y --no-install-recommends \
    curl wget git jq bc socat conntrack ipset \
    apt-transport-https ca-certificates gnupg lsb-release \
    open-iscsi nfs-common gettext-base
  log_success "System packages installed"
}

configure_kernel() {
  log_info "Configuring kernel settings..."
  modprobe overlay 2>/dev/null || true
  modprobe br_netfilter 2>/dev/null || true

  tee /etc/modules-load.d/k8s.conf >/dev/null <<'EOF'
overlay
br_netfilter
EOF

  tee /etc/sysctl.d/99-k8s.conf >/dev/null <<'EOF'
net.bridge.bridge-nf-call-iptables  = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward                 = 1
vm.max_map_count                    = 262144
EOF
  sysctl --system -q
  log_success "Kernel settings applied"
}

main() {
  log_info "=== Installing Prerequisites ==="
  check_os
  check_hardware
  install_packages
  configure_kernel
  log_success "=== Prerequisites complete ==="
}

main "$@"
