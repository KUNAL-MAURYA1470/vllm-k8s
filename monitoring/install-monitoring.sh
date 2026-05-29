#!/usr/bin/env bash
# monitoring/install-monitoring.sh - Standalone monitoring installer
# Can be run independently or called from scripts/install_monitoring.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../configs/cluster.env"
source "${SCRIPT_DIR}/../configs/monitoring.env"

exec "${SCRIPT_DIR}/../scripts/install_monitoring.sh" "$@"
