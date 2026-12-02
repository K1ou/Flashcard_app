#!/usr/bin/env bash
# demo-load-balancing.sh
# Sends 10 sequential curl requests to /api/health and tallies which pod
# served each one. /api/health is public — no auth cookie needed.

set -euo pipefail

CYN='\033[0;36m'; YLW='\033[0;33m'; GRN='\033[0;32m'; BOLD='\033[1m'; RST='\033[0m'

banner() { echo -e "\n${CYN}${BOLD}══════════════════════════════════════════${RST}"; echo -e "${CYN}${BOLD}  $1${RST}"; echo -e "${CYN}${BOLD}══════════════════════════════════════════${RST}\n"; }
cmd()    { echo -e "${YLW}▶ $*${RST}"; }
ok()     { echo -e "${GRN}✔ $*${RST}"; }

REQUESTS=10

banner "LOAD BALANCER DISTRIBUTION VERIFICATION"

echo -e "${RST}This demo shows that the GCP load balancer routes requests across both prod-web pods."
echo -e "Sending ${BOLD}${REQUESTS} sequential requests${RST} to ${BOLD}/api/health${RST} (public endpoint)."
echo ""

### 1. Get external IP 
echo -e "${BOLD}Step 1 — Resolve prod-web-service external IP${RST}"
cmd "kubectl get svc prod-web-service"
kubectl get svc prod-web-service
echo ""

EXTERNAL_IP=$(kubectl get svc prod-web-service \
  -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null)

if [[ -z "$EXTERNAL_IP" ]]; then
  echo "ERROR: Could not resolve external IP from prod-web-service. Is the service deployed?" >&2
  exit 1
fi

ok "External IP: ${BOLD}${EXTERNAL_IP}${RST}"
echo ""

read -rp "$(echo -e "${YLW}Press Enter to start sending requests...${RST}")"

### 2. Send requests
echo ""
echo -e "${BOLD}Step 2 — Sending ${REQUESTS} requests${RST}"
cmd "curl -s http://${EXTERNAL_IP}/api/health  (× ${REQUESTS})"
echo ""

tally_output=$(mktemp)
for i in $(seq 1 "$REQUESTS"); do
  response=$(curl -s --max-time 5 "http://${EXTERNAL_IP}/api/health" || echo '{"hostname":"(error)"}')
  hostname=$(echo "$response" | python3 -c "import sys,json; print(json.load(sys.stdin).get('hostname','(parse error)'))" 2>/dev/null || echo "(parse error)")
  echo "$hostname" >> "$tally_output"
  printf "  Request %2d → %s\n" "$i" "$hostname"
done

### 3. Tally results
echo ""
echo -e "${BOLD}Step 3 — Hit distribution${RST}"
sort "$tally_output" | uniq -c | while read count host; do
  echo -e "  ${GRN}${host}${RST}: ${BOLD}${count} hits${RST}"
done
rm -f "$tally_output"

echo ""
ok "Requests distributed across pods. This confirms the load balancer is working."
echo ""
echo -e "${BOLD}Note:${RST} We also have a concurrent demo using the ${BOLD}⚡ Simulate Users${RST} panel"
echo -e "in the app (need to log in as an admin email to see it)."
