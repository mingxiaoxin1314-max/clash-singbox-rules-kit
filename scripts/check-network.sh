#!/usr/bin/env bash
# ==============================================================================
# 本地网络与代理端口连通性、DNS 解析及 TLS 握手自检脚本 (Linux / macOS)
# ==============================================================================

set -euo pipefail

PROXY_HOST="127.0.0.1"
PROXY_PORT="7890"
TIMEOUT=5
TEST_DOMAINS=("www.baidu.com" "github.com" "www.google.com")

usage() {
  cat <<'EOF'
用法:
  ./check-network.sh [--host 127.0.0.1] [--port 7890] [--timeout 5]

选项:
  --host <IP>       代理监听地址（默认: 127.0.0.1）
  --port <PORT>     代理监听端口（默认: 7890）
  --timeout <SEC>   单次超时时间，单位秒（默认: 5）
  -h, --help        显示帮助信息
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host)    PROXY_HOST="$2"; shift 2 ;;
    --port)    PROXY_PORT="$2"; shift 2 ;;
    --timeout) TIMEOUT="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf '[ERROR] 未知参数: %s\n' "$1" >&2; usage; exit 1 ;;
  esac
done

log_pass() { printf '\033[32m[PASS]\033[0m %s\n' "$*"; }
log_warn() { printf '\033[33m[WARN]\033[0m %s\n' "$*"; }
log_fail() { printf '\033[31m[FAIL]\033[0m %s\n' "$*"; }
log_info() { printf '\033[36m[INFO]\033[0m %s\n' "$*"; }

check_tcp_port() {
  local host="$1" port="$2"
  if command -v nc >/dev/null 2>&1; then
    nc -z -w "$TIMEOUT" "$host" "$port" >/dev/null 2>&1
    return $?
  fi
  if command -v curl >/dev/null 2>&1; then
    curl --silent --connect-timeout "$TIMEOUT" "telnet://${host}:${port}" </dev/null >/dev/null 2>&1 || true
  fi
  (exec 3<>"/dev/tcp/${host}/${port}") >/dev/null 2>&1
}

resolve_domain() {
  local domain="$1"
  if command -v dig >/dev/null 2>&1; then
    dig +short +time="$TIMEOUT" "$domain" A | grep -E '^[0-9]+\.' | paste -sd ',' -
  elif command -v getent >/dev/null 2>&1; then
    getent ahostsv4 "$domain" | awk '{print $1}' | sort -u | paste -sd ',' -
  elif command -v nslookup >/dev/null 2>&1; then
    nslookup "$domain" 2>/dev/null | awk '/^Address: / {print $2}' | grep -E '^[0-9]+\.' | paste -sd ',' -
  else
    printf ''
  fi
}

printf '=== 1. 本地代理端口与环境变量 ===\n'
PORT_OK=0
if check_tcp_port "$PROXY_HOST" "$PROXY_PORT"; then
  PORT_OK=1
  log_pass "代理端口 ${PROXY_HOST}:${PROXY_PORT} TCP 连通正常"
else
  log_fail "无法连接代理端口 ${PROXY_HOST}:${PROXY_PORT}，请检查客户端是否运行"
fi

for var in http_proxy https_proxy all_proxy no_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY NO_PROXY; do
  if [[ -n "${!var:-}" ]]; then
    log_info "环境变量 ${var}=${!var}"
  fi
done

printf '\n=== 2. DNS 解析与 Fake-IP 状态检测 ===\n'
for domain in "${TEST_DOMAINS[@]}"; do
  ips="$(resolve_domain "$domain" || true)"
  if [[ -z "$ips" ]]; then
    log_fail "${domain} DNS 解析失败或未找到可用解析工具 (dig/getent/nslookup)"
  elif [[ "$ips" =~ ^198\.(18|19)\. ]]; then
    log_pass "${domain} -> ${ips} (命中 Fake-IP 198.18.0.0/15)"
  else
    log_info "${domain} -> ${ips} (真实 IP 解析)"
  fi
done

printf '\n=== 3. 代理 HTTP/TLS 握手自检 ===\n'
if [[ "$PORT_OK" -eq 0 ]]; then
  log_warn "跳过代理链路检测，因为本地代理端口未连通"
  exit 1
fi

if ! command -v curl >/dev/null 2>&1; then
  log_fail "未安装 curl，无法执行 HTTP/TLS 握手检测"
  exit 1
fi

PROXY_URL="http://${PROXY_HOST}:${PROXY_PORT}"
for domain in "${TEST_DOMAINS[@]}"; do
  url="https://${domain}/"
  if result="$(curl -I -sS --proxy "$PROXY_URL" --connect-timeout "$TIMEOUT" --max-time "$((TIMEOUT * 2))" \
    -o /dev/null -w '%{http_code} %{time_total}' "$url" 2>&1)"; then
    code="${result%% *}"
    elapsed="${result##* }"
    log_pass "${url} | HTTP ${code} | 耗时 ${elapsed}s"
  else
    log_fail "${url} 请求或 TLS 握手失败: ${result}"
  fi
done

