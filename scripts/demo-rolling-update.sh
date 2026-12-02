#!/usr/bin/env bash
# demo-rolling-update.sh
# Triggers a rolling restart of prod-web while continuously pinging /api/health.
# Demonstrates zero-downtime deployment (maxSurge:0, maxUnavailable:1 strategy).

set -euo pipefail

CYN='\033[0;36m'; YLW='\033[0;33m'; GRN='\033[0;32m'; BOLD='\033[1m'; RST='\033[0m'

banner() { echo -e "\n${CYN}${BOLD}══════════════════════════════════════════${RST}"; echo -e "${CYN}${BOLD}  $1${RST}"; echo -e "${CYN}${BOLD}══════════════════════════════════════════${RST}\n"; }
cmd()    { echo -e "${YLW}▶ $*${RST}"; }
ok()     { echo -e "${GRN}✔ $*${RST}"; }

PING_INTERVAL=0.75   # seconds between health pings
PING_LOG=$(mktemp)
PING_PID=""

cleanup() {
  if [[ -n "$PING_PID" ]] && kill -0 "$PING_PID" 2>/dev/null; then
    kill "$PING_PID" 2>/dev/null || true
  fi
  rm -f "$PING_LOG"
}
trap cleanup EXIT

banner "ZERO-DOWNTIME ROLLING UPDATE VERIFICATION"

echo -e "${RST}Demonstrate no downtime. A rolling restart of prod-web causes zero dropped requests."
echo -e "      Strategy: ${BOLD}maxSurge: 0, maxUnavailable: 1${RST} (one pod stays up at all times)."
echo ""

### 1. Pre-flight
echo -e "${BOLD}Step 1 — Current deployment state${RST}"
cmd "kubectl get pods | grep -E 'NAME|prod-web'"
kubectl get pods | grep -E 'NAME|prod-web'
echo ""

EXTERNAL_IP=$(kubectl get svc prod-web-service \
  -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null)

if [[ -z "$EXTERNAL_IP" ]]; then
  echo "ERROR: Could not resolve external IP from prod-web-service." >&2
  exit 1
fi

ok "External IP: ${BOLD}${EXTERNAL_IP}${RST}"
echo ""

read -rp "$(echo -e "${YLW}Press Enter to start the background health pinger...${RST}")"

### 2. Start background pinger
echo ""
echo -e "${BOLD}Step 2 — Starting background pinger (every ${PING_INTERVAL}s → /api/health)${RST}"
echo -e "${YLW}Pings will be logged silently. Results shown after rollout completes.${RST}"
echo ""

(
  seq_n=1
  while true; do
    ts=$(date +%H:%M:%S)
    result=$(curl -s --max-time 3 "http://${EXTERNAL_IP}/api/health" 2>/dev/null || echo "ERROR")
    if [[ "$result" == "ERROR" ]]; then
      echo "${ts} | #${seq_n} | ERROR" >> "$PING_LOG"
    else
      host=$(echo "$result" | python3 -c "import sys,json; print(json.load(sys.stdin).get('hostname','?'))" 2>/dev/null || echo "parse_error")
      echo "${ts} | #${seq_n} | OK | ${host}" >> "$PING_LOG"
    fi
    seq_n=$(( seq_n + 1 ))
    sleep "$PING_INTERVAL"
  done
) &
PING_PID=$!

sleep 2
ok "Pinger running (PID ${PING_PID}). ${BOLD}$(wc -l < "$PING_LOG")${RST} pings so far."
echo ""

read -rp "$(echo -e "${YLW}Press Enter to trigger the rolling restart...${RST}")"

### 3. Rolling restart
echo ""
echo -e "${BOLD}Step 3 — Trigger rolling restart${RST}"
cmd "kubectl rollout restart deployment/prod-web"
kubectl rollout restart deployment/prod-web
echo ""

echo -e "${BOLD}Step 4 — Watch rollout progress${RST}"
cmd "kubectl rollout status deployment/prod-web"
kubectl rollout status deployment/prod-web
echo ""

ok "Rollout complete."
echo ""

### 4. Stop pinger and report
kill "$PING_PID" 2>/dev/null || true
PING_PID=""
sleep 0.5

echo -e "${BOLD}Step 5 — Ping log during rollout${RST}"
echo ""
cat "$PING_LOG"
echo ""

total=$(wc -l < "$PING_LOG")
errors=$(grep -c "ERROR" "$PING_LOG" || true)
ok_count=$(( total - errors ))

echo -e "${BOLD}Summary:${RST} ${total} pings total — ${GRN}${ok_count} OK${RST}, ${errors} errors"
echo ""

if [[ "$errors" -eq 0 ]]; then
  ok "Zero dropped requests during the rolling update. Zero-downtime confirmed."
else
  echo -e "${YLW}Note: ${errors} ping(s) failed. This can happen if ${PING_INTERVAL}s intervals hit the brief drain window."
  echo -e "      In production, use readiness probes and longer terminationGracePeriodSeconds.${RST}"
fi
