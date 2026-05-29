#!/usr/bin/env bash
# validate_vllm.sh - Validate vLLM deployment and API health
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../configs/cluster.env"
source "${SCRIPT_DIR}/../configs/model.env"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
PASS=0; FAIL=0

log_info()  { echo -e "${BLUE}[INFO]${NC}    $*"; }
pass()      { echo -e "${GREEN}[PASS]${NC}    $*"; (( PASS++ )); }
fail()      { echo -e "${RED}[FAIL]${NC}    $*"; (( FAIL++ )); }
warn()      { echo -e "${YELLOW}[WARN]${NC}    $*"; }

get_vllm_endpoint() {
  # Try NodePort service first, then port-forward fallback
  local node_ip
  node_ip=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}' 2>/dev/null)
  local node_port
  node_port=$(kubectl get svc vllm -n "${NAMESPACE}" \
    -o jsonpath='{.spec.ports[0].nodePort}' 2>/dev/null || echo "${VLLM_PORT}")
  echo "http://${node_ip}:${node_port}"
}

check_pod_running() {
  local pod_count
  pod_count=$(kubectl get pods -n "${NAMESPACE}" -l app=vllm \
    --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l)
  (( pod_count > 0 )) && pass "vLLM pod running: ${pod_count}" || \
    fail "No vLLM pods in Running state"
}

check_pod_ready() {
  local ready
  ready=$(kubectl get pods -n "${NAMESPACE}" -l app=vllm --no-headers 2>/dev/null | \
    grep "1/1\|2/2" | wc -l)
  (( ready > 0 )) && pass "vLLM pod ready" || \
    warn "vLLM pod not yet ready (model may still be loading)"
}

check_api_health() {
  local endpoint
  endpoint=$(get_vllm_endpoint)
  log_info "Testing API health: ${endpoint}/health"

  local http_code
  http_code=$(curl -sf -o /dev/null -w "%{http_code}" \
    --max-time 10 "${endpoint}/health" 2>/dev/null || echo "000")

  [[ "${http_code}" == "200" ]] && pass "API /health: HTTP ${http_code}" || \
    fail "API /health: HTTP ${http_code} (endpoint: ${endpoint})"
}

check_models_endpoint() {
  local endpoint
  endpoint=$(get_vllm_endpoint)
  log_info "Testing /v1/models..."

  local response
  response=$(curl -sf --max-time 10 "${endpoint}/v1/models" 2>/dev/null || echo "")

  if echo "${response}" | jq -e '.data[0].id' &>/dev/null; then
    local model_id
    model_id=$(echo "${response}" | jq -r '.data[0].id')
    pass "Model loaded: ${model_id}"
  else
    fail "Could not retrieve model list from /v1/models"
  fi
}

check_inference() {
  local endpoint
  endpoint=$(get_vllm_endpoint)
  log_info "Running sample inference..."

  local response
  response=$(curl -sf --max-time 60 \
    -H "Content-Type: application/json" \
    -d "{
      \"model\": \"${MODEL_ID}\",
      \"messages\": [{\"role\": \"user\", \"content\": \"Say hello in one word.\"}],
      \"max_tokens\": 10,
      \"temperature\": 0
    }" \
    "${endpoint}/v1/chat/completions" 2>/dev/null || echo "")

  if echo "${response}" | jq -e '.choices[0].message.content' &>/dev/null; then
    local reply
    reply=$(echo "${response}" | jq -r '.choices[0].message.content')
    pass "Inference successful: \"${reply}\""
  else
    fail "Inference failed (response: ${response:0:200})"
  fi
}

summary() {
  echo ""
  echo "================================"
  echo "vLLM Validation: PASS=${PASS} FAIL=${FAIL}"
  echo "================================"
  (( FAIL == 0 )) && return 0 || return 1
}

main() {
  log_info "=== vLLM Validation ==="
  check_pod_running
  check_pod_ready
  check_api_health
  check_models_endpoint
  check_inference
  summary
}

main "$@"
