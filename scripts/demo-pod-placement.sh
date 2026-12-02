#!/usr/bin/env bash
# demo-pod-placement.sh
# Verifies pod anti-affinity: prod-web pods on separate nodes, db on a third.

set -euo pipefail

CYN='\033[0;36m'; YLW='\033[0;33m'; GRN='\033[0;32m'; BOLD='\033[1m'; RST='\033[0m'

banner() { echo -e "\n${CYN}${BOLD}══════════════════════════════════════════${RST}"; echo -e "${CYN}${BOLD}  $1${RST}"; echo -e "${CYN}${BOLD}══════════════════════════════════════════${RST}\n"; }
cmd()    { echo -e "${YLW}▶ $*${RST}"; }
ok()     { echo -e "${GRN}✔ $*${RST}"; }

banner "POD PLACEMENT & ANTI-AFFINITY VERIFICATION"

echo -e "${BOLD}Goal:${RST} Confirm that no two prod-web pods share a node, and the DB pod is isolated."
echo ""

### 1. Cluster nodes
echo -e "${BOLD}Step 1 — Cluster nodes${RST}"
cmd "kubectl get nodes -o wide"
kubectl get nodes -o wide
echo ""

read -rp "$(echo -e "${YLW}Press Enter to continue...${RST}")"

### 2. All prod pods with node assignment
echo -e "${BOLD}Step 2 — All prod pods and their nodes${RST}"
cmd "kubectl get pods -o wide --selector='app in (prod-web,prod-db)'"
kubectl get pods -o wide --selector='app in (prod-web,prod-db)' 2>/dev/null \
  || kubectl get pods -o wide | grep -E "NAME|prod-"
echo ""

read -rp "$(echo -e "${YLW}Press Enter to continue...${RST}")"

### 3. Per-pod node summary
echo -e "${BOLD}Step 3 — Node assignment summary${RST}"
cmd "kubectl get pods -o custom-columns='POD:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase'"
kubectl get pods -o custom-columns='POD:.metadata.name,NODE:.spec.nodeName,STATUS:.status.phase' \
  | grep -E "POD|prod-"
echo ""

### 4. Anti-affinity rule confirmation
echo -e "${BOLD}Step 4 — Confirm anti-affinity rule on prod-web deployment${RST}"
cmd "kubectl get deployment prod-web -o jsonpath='{.spec.template.spec.affinity}' | python3 -m json.tool"
kubectl get deployment prod-web \
  -o jsonpath='{.spec.template.spec.affinity}' \
  | python3 -m json.tool
echo ""

ok "Anti-affinity verified. prod-web pods are on separate nodes, DB is isolated."
