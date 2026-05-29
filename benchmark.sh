#!/usr/bin/env bash
# benchmark.sh - Benchmark vLLM inference performance
# Usage: ./benchmark.sh [--requests N] [--concurrency N] [--max-tokens N]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/configs/cluster.env"
source "${SCRIPT_DIR}/configs/model.env"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; BOLD='\033[1m'; NC='\033[0m'
log_info()    { echo -e "${BLUE}[INFO]${NC}    $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}      $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}    $*"; }
log_error()   { echo -e "${RED}[ERROR]${NC}   $*" >&2; }

# Defaults
TOTAL_REQUESTS=20
CONCURRENCY=4
MAX_TOKENS=100
PROMPT="Explain the benefits of AMD Instinct MI300X GPUs for AI inference in two sentences."

for arg in "$@"; do
  case $arg in
    --requests)    shift; TOTAL_REQUESTS="$1" ;;
    --concurrency) shift; CONCURRENCY="$1" ;;
    --max-tokens)  shift; MAX_TOKENS="$1" ;;
    --help|-h)
      echo "Usage: $0 [--requests N] [--concurrency N] [--max-tokens N]"
      exit 0 ;;
  esac
done

get_endpoint() {
  local node_ip
  node_ip=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}' 2>/dev/null)
  echo "http://${node_ip}:30800"
}

# Single request with timing; outputs: latency_ms token_count
single_request() {
  local endpoint="$1"
  local start end latency tokens response

  start=$(date +%s%3N)
  response=$(curl -sf --max-time 120 \
    -H "Content-Type: application/json" \
    -d "{
      \"model\": \"${MODEL_ID}\",
      \"messages\": [{\"role\": \"user\", \"content\": \"${PROMPT}\"}],
      \"max_tokens\": ${MAX_TOKENS},
      \"temperature\": 0
    }" \
    "${endpoint}/v1/chat/completions" 2>/dev/null || echo "")
  end=$(date +%s%3N)

  latency=$(( end - start ))
  tokens=$(echo "${response}" | jq -r '.usage.completion_tokens // 0' 2>/dev/null || echo 0)
  echo "${latency} ${tokens}"
}

run_concurrent_batch() {
  local endpoint="$1"
  local batch_size="$2"
  local tmpdir
  tmpdir=$(mktemp -d)
  trap "rm -rf ${tmpdir}" RETURN

  local pids=()
  for (( i=0; i<batch_size; i++ )); do
    single_request "${endpoint}" > "${tmpdir}/${i}.out" &
    pids+=($!)
  done

  for pid in "${pids[@]}"; do
    wait "${pid}" 2>/dev/null || true
  done

  cat "${tmpdir}"/*.out
}

compute_stats() {
  # Input: lines of "latency_ms token_count"
  local data="$1"
  local count total_lat total_tok min_lat max_lat

  count=$(echo "${data}" | wc -l)
  total_lat=$(echo "${data}" | awk '{s+=$1} END{print s+0}')
  total_tok=$(echo "${data}" | awk '{s+=$2} END{print s+0}')
  min_lat=$(echo "${data}" | awk 'NR==1{m=$1} $1<m{m=$1} END{print m+0}')
  max_lat=$(echo "${data}" | awk 'NR==1{m=$1} $1>m{m=$1} END{print m+0}')

  # P95 latency
  local p95
  p95=$(echo "${data}" | awk '{print $1}' | sort -n | \
    awk -v n="${count}" 'NR==int(n*0.95)+1{print $1}')

  local avg_lat=$(( total_lat / count ))
  local avg_tok=$(( total_tok / count ))

  echo "${count} ${avg_lat} ${p95:-${max_lat}} ${min_lat} ${max_lat} ${total_tok} ${total_lat}"
}

main() {
  local endpoint
  endpoint=$(get_endpoint)

  echo -e "${BOLD}=== vLLM MI300X Benchmark ===${NC}"
  log_info "Endpoint:    ${endpoint}"
  log_info "Model:       ${MODEL_ID}"
  log_info "Requests:    ${TOTAL_REQUESTS}"
  log_info "Concurrency: ${CONCURRENCY}"
  log_info "Max tokens:  ${MAX_TOKENS}"
  echo ""

  # Verify API is up
  curl -sf --max-time 10 "${endpoint}/health" >/dev/null || {
    log_error "API not reachable at ${endpoint}/health"
    exit 1
  }

  # Warmup
  log_info "Warming up (1 request)..."
  single_request "${endpoint}" >/dev/null
  log_success "Warmup done"

  # Benchmark
  log_info "Running ${TOTAL_REQUESTS} requests (concurrency=${CONCURRENCY})..."
  local all_results=""
  local batches=$(( (TOTAL_REQUESTS + CONCURRENCY - 1) / CONCURRENCY ))
  local completed=0
  local bench_start bench_end

  bench_start=$(date +%s%3N)
  for (( b=0; b<batches; b++ )); do
    local remaining=$(( TOTAL_REQUESTS - completed ))
    local batch_size=$(( remaining < CONCURRENCY ? remaining : CONCURRENCY ))
    local batch_results
    batch_results=$(run_concurrent_batch "${endpoint}" "${batch_size}")
    all_results+="${batch_results}"$'\n'
    completed=$(( completed + batch_size ))
    printf "\r  Progress: %d/%d" "${completed}" "${TOTAL_REQUESTS}"
  done
  bench_end=$(date +%s%3N)
  echo ""

  # Remove empty lines
  all_results=$(echo "${all_results}" | grep -v '^$' || true)
  local actual_count
  actual_count=$(echo "${all_results}" | wc -l)

  if (( actual_count == 0 )); then
    log_error "No successful requests"
    exit 1
  fi

  # Compute stats
  local stats
  stats=$(compute_stats "${all_results}")
  read -r count avg_lat p95_lat min_lat max_lat total_tok total_lat <<< "${stats}"

  local wall_time_s=$(( (bench_end - bench_start) / 1000 ))
  (( wall_time_s == 0 )) && wall_time_s=1
  local rps=$(( count / wall_time_s ))
  local tps=$(( total_tok / wall_time_s ))

  # Report
  echo ""
  echo -e "${BOLD}╔══════════════════════════════════════════╗${NC}"
  echo -e "${BOLD}║         Benchmark Results                ║${NC}"
  echo -e "${BOLD}╠══════════════════════════════════════════╣${NC}"
  printf  "║  %-22s %16s  ║\n" "Successful requests:"  "${count}/${TOTAL_REQUESTS}"
  printf  "║  %-22s %13s ms  ║\n" "Avg latency:"         "${avg_lat}"
  printf  "║  %-22s %13s ms  ║\n" "P95 latency:"         "${p95_lat}"
  printf  "║  %-22s %13s ms  ║\n" "Min latency:"         "${min_lat}"
  printf  "║  %-22s %13s ms  ║\n" "Max latency:"         "${max_lat}"
  printf  "║  %-22s %13s /s  ║\n" "Requests/sec:"        "${rps}"
  printf  "║  %-22s %13s /s  ║\n" "Tokens/sec:"          "${tps}"
  printf  "║  %-22s %16s  ║\n" "Total tokens:"        "${total_tok}"
  printf  "║  %-22s %13s s   ║\n" "Wall time:"           "${wall_time_s}"
  echo -e "${BOLD}╚══════════════════════════════════════════╝${NC}"
  echo ""
  log_success "Benchmark complete"
}

main "$@"
