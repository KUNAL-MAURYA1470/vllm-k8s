#!/usr/bin/env bash
# install_helm.sh - Install Helm package manager
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../configs/cluster.env"

RED='\033[0;31m'; GREEN='\033[0;32m'; BLUE='\033[0;34m'; NC='\033[0m'
log_info()    { echo -e "${BLUE}[INFO]${NC}    $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}      $*"; }
log_error()   { echo -e "${RED}[ERROR]${NC}   $*" >&2; }

main() {
  log_info "=== Installing Helm ==="

  if command -v helm &>/dev/null; then
    local current
    current=$(helm version --short 2>/dev/null | grep -oP 'v[\d.]+')
    log_success "Helm already installed: ${current}"
    return 0
  fi

  log_info "Downloading Helm ${HELM_VERSION}..."
  local tmp
  tmp=$(mktemp -d)
  trap "rm -rf ${tmp}" EXIT

  curl -fsSL "https://get.helm.sh/helm-${HELM_VERSION}-linux-amd64.tar.gz" \
    -o "${tmp}/helm.tar.gz"
  tar -xzf "${tmp}/helm.tar.gz" -C "${tmp}"
  sudo install -m 755 "${tmp}/linux-amd64/helm" /usr/local/bin/helm

  helm version --short
  log_success "=== Helm ${HELM_VERSION} installed ==="
}

main "$@"
