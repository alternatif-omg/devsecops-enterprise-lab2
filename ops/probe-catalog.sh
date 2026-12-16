#!/usr/bin/env bash
# Periodic HTTPS health & data-integrity probe for staging and prod catalogs.
# Supports direct execution (e.g. from laptop/Tailnet) or remote execution inside CLIENT-01 via R1.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: probe-catalog.sh [options]
  --mode <direct|client01>   Probe directly via local curl or via R1 -> CLIENT-01 (default: direct)
  --count <N>                Number of probe intervals (default: 1)
  --interval <sec>           Seconds between intervals (default: 5)
  --target-ip <ip>           Ingress IP for --resolve (default: 10.77.20.10)
  --ca-cert <path>           Lab CA certificate path (default: local/pki/lab-ca.crt in direct mode, /root/lab-ca.crt in client01)
  --r1-host <user@ip>        Router SSH target when --mode client01 (required for client01)
  --r1-key <path>            SSH private key path for R1
  --known-hosts <path>       SSH known_hosts path for R1
  --fail-on-error            Exit non-zero if any sample fails (default: 0)
EOF
}

MODE="${PROBE_MODE:-direct}"
COUNT="${PROBE_COUNT:-1}"
INTERVAL="${PROBE_INTERVAL:-5}"
TARGET_IP="${TARGET_IP:-10.77.20.10}"
CA_CERT="${CA_CERT:-}"
R1_HOST="${R1_HOST:-}"
R1_KEY="${R1_KEY:-}"
KNOWN_HOSTS="${KNOWN_HOSTS:-}"
STAGING_HOST="${STAGING_HOST:-staging.lab.test}"
PROD_HOST="${PROD_HOST:-prod.lab.test}"
STAGING_EXPECT="${STAGING_EXPECT:-Kopi Uji}"
PROD_EXPECT="${PROD_EXPECT:-Kopi Reguler}"
FAIL_ON_ERROR=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --mode) MODE="$2"; shift 2 ;;
    --count) COUNT="$2"; shift 2 ;;
    --interval) INTERVAL="$2"; shift 2 ;;
    --target-ip) TARGET_IP="$2"; shift 2 ;;
    --ca-cert) CA_CERT="$2"; shift 2 ;;
    --r1-host) R1_HOST="$2"; shift 2 ;;
    --r1-key) R1_KEY="$2"; shift 2 ;;
    --known-hosts) KNOWN_HOSTS="$2"; shift 2 ;;
    --fail-on-error) FAIL_ON_ERROR=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 2 ;;
  esac
done

TMPKEY=""
cleanup() {
  if [ -n "$TMPKEY" ] && [ -f "$TMPKEY" ]; then
    rm -f "$TMPKEY"
  fi
}
trap cleanup EXIT

if [ "$MODE" = "direct" ]; then
  CA_CERT="${CA_CERT:-local/pki/lab-ca.crt}"
  if [ ! -f "$CA_CERT" ]; then
    echo "CA cert not found: $CA_CERT" >&2
    exit 1
  fi
elif [ "$MODE" = "client01" ]; then
  CA_CERT="${CA_CERT:-/root/lab-ca.crt}"
  if [ -z "$R1_HOST" ] || [ -z "$R1_KEY" ] || [ -z "$KNOWN_HOSTS" ]; then
    echo "--r1-host, --r1-key, and --known-hosts are required in client01 mode" >&2
    exit 2
  fi
  TMPKEY=$(mktemp /tmp/ops_r1_key.XXXXXX)
  cp "$R1_KEY" "$TMPKEY"
  chmod 600 "$TMPKEY"
else
  echo "Invalid --mode: $MODE" >&2
  exit 2
fi

run_curl() {
  local host="$1"
  if [ "$MODE" = "direct" ]; then
    curl -sS -w "\n%{http_code} %{time_total}" \
      --cacert "$CA_CERT" \
      --resolve "${host}:443:${TARGET_IP}" \
      "https://${host}/products/SKU-001" 2>/dev/null || printf "\n000 0.000"
  else
    ssh -n -o BatchMode=yes -o StrictHostKeyChecking=yes \
      -o UserKnownHostsFile="$KNOWN_HOSTS" -i "$TMPKEY" "$R1_HOST" \
      "cid=\$(docker ps -q --filter 'name=CLIENT-01'); docker exec \"\$cid\" curl -sS -w '\n%{http_code} %{time_total}' --cacert '$CA_CERT' --resolve '${host}:443:${TARGET_IP}' 'https://${host}/products/SKU-001'" \
      2>/dev/null || printf "\n000 0.000"
  fi
}

check_one() {
  local host="$1" expected="$2"
  local raw meta code dur body
  raw=$(run_curl "$host")
  meta=$(printf '%s\n' "$raw" | tail -n1)
  code=$(printf '%s\n' "$meta" | awk '{print $1}')
  dur=$(printf '%s\n' "$meta" | awk '{print $2}')
  body=$(printf '%s\n' "$raw" | sed '$d' | tr -d '\r\n')
  if [ "$code" = "200" ] && [[ "$body" == *"$expected"* ]]; then
    printf "%s %s OK(%s)" "$code" "$dur" "$expected"
    return 0
  else
    printf "%s %s FAIL(%s)" "$code" "$dur" "${body:0:40}"
    return 1
  fi
}

failures=0
echo "UTC | STAGING ($STAGING_HOST) | PROD ($PROD_HOST)"
for i in $(seq 1 "$COUNT"); do
  ts=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
  stg_out=$(check_one "$STAGING_HOST" "$STAGING_EXPECT") || failures=$((failures + 1))
  prd_out=$(check_one "$PROD_HOST" "$PROD_EXPECT") || failures=$((failures + 1))
  printf "%s | stg: %s | prod: %s\n" "$ts" "$stg_out" "$prd_out"
  if [ "$i" -lt "$COUNT" ]; then
    sleep "$INTERVAL"
  fi
done

if [ "$FAIL_ON_ERROR" -eq 1 ] && [ "$failures" -gt 0 ]; then
  echo "Detected $failures failed sample(s)" >&2
  exit 1
fi
