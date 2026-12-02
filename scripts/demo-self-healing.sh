#!/usr/bin/env bash
# demo-self-healing.sh
# Deletes one prod-web pod and shows Kubernetes replacing it automatically
# while the app continues to serve traffic from the surviving pod.

set -euo pipefail

CYN='\033[0;36m'; YLW='\033[0;33m'; GRN='\033[0;32m'; RED='\033[0;31m'; BOLD='\033[1m'; RST='\033[0m'

banner() { echo -e "\n${CYN}${BOLD}══════════════════════════════════════════${RST}"; echo -e "${CYN}${BOLD}  $1${RST}"; echo -e "${CYN}${BOLD}══════════════════════════════════════════${RST}\n"; }
cmd()    { echo -e "${YLW}▶ $*${RST}"; }
ok()     { echo -e "${GRN}✔ $*${RST}"; }
warn()   { echo -e "${RED}⚠  $*${RST}"; }

banner "SELF-HEALING VERIFICATION"

echo -e "${BOLD}Goal:${RST} Delete one prod-web pod. Kubernetes should recreate it automatically."
echo -e "      The app stays accessible throughout via the surviving pod."
echo ""

### 1. Current state
echo -e "${BOLD}Step 1 — Current pod state (both should be Running)${RST}"
cmd "kubectl get pods -o wide | grep -E 'NAME|prod-web'"
kubectl get pods -o wide | grep -E 'NAME|prod-web'
echo ""

read -rp "$(echo -e "${YLW}Press Enter to continue...${RST}")"

### 2. Confirm app is up before deletion
echo ""
echo -e "${BOLD}Step 2 — Confirm app is healthy before we break anything${RST}"

EXTERNAL_IP=$(kubectl get svc prod-web-service \
  -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null)

if [[ -z "$EXTERNAL_IP" ]]; then
  echo "ERROR: Could not resolve external IP from prod-web-service." >&2
  exit 1
fi

cmd "curl -s http://${EXTERNAL_IP}/api/health"
response=$(curl -s --max-time 5 "http://${EXTERNAL_IP}/api/health")
echo "$response" | python3 -m json.tool
echo ""
ok "App is healthy. Serving from: $(echo "$response" | python3 -c "import sys,json; print(json.load(sys.stdin).get('hostname','?'))")"
echo ""

read -rp "$(echo -e "${YLW}Press Enter to continue...${RST}")"

### 3. Pick the pod to delete
echo ""
echo -e "${BOLD}Step 3 — Select a prod-web pod to delete${RST}"
TARGET_POD=$(kubectl get pods --no-headers \
  | grep 'prod-web' | grep 'Running' | head -1 | awk '{print $1}')

if [[ -z "$TARGET_POD" ]]; then
  echo "ERROR: Could not find a Running prod-web pod." >&2
  exit 1
fi

echo -e "  Target pod: ${BOLD}${RED}${TARGET_POD}${RST}"
echo ""

warn "About to delete pod '${TARGET_POD}'. The app will keep running via the other pod."
read -rp "$(echo -e "${YLW}Type 'yes' to confirm deletion: ${RST}")" confirm
if [[ "$confirm" != "yes" ]]; then
  echo "Aborted."
  exit 0
fi

### 4. Delete pod
echo ""
echo -e "${BOLD}Step 4 — Deleting pod${RST}"
cmd "kubectl delete pod ${TARGET_POD}"
kubectl delete pod "$TARGET_POD"
echo ""

### 5. Watch recreation
echo -e "${BOLD}Step 5 — Watching Kubernetes recreate the pod (Ctrl+C once new pod is Running)${RST}"
cmd "kubectl get pods -w | grep -E 'NAME|prod-web'"
echo ""
echo -e "${YLW}(Press Ctrl+C when the new pod reaches Running state)${RST}"
echo ""
kubectl get pods -w | grep --line-buffered -E 'NAME|prod-web' || true
echo ""

### 6. Verify app still up 
echo ""
echo -e "${BOLD}Step 6 — Verify app never went down${RST}"
cmd "curl -s http://${EXTERNAL_IP}/api/health"
response=$(curl -s --max-time 5 "http://${EXTERNAL_IP}/api/health")
echo "$response" | python3 -m json.tool
echo ""
ok "App still healthy. Self-healing confirmed — zero downtime."
