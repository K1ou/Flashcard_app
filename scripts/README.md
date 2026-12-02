# Demo Scripts — ECE 9016 HA Presentation

Shell scripts for demonstrating High Availability, load balancing, self-healing, and zero-downtime updates.

---

## Requirements

| Tool | Notes |
|---|---|
| `gcloud` | Must be authenticated (see Troubleshooting) |
| `kubectl` | Must be pointed at the GKE cluster (see Troubleshooting) |
| `gke-gcloud-auth-plugin` | Required for kubectl to work with GKE. [Guide](https://cloud.google.com/kubernetes-engine/docs/how-to/cluster-access-for-kubectl#install_plugin) |
| `python3` | |
| `curl` | |

---

## Setup (run once before the presentation)

**1. Authenticate gcloud:**
```bash
gcloud auth login
gcloud config set project ece9016group10
```

**2. Point kubectl at the GKE cluster:**
```bash
gcloud container clusters get-credentials ece9016-cluster \
  --region us-central1 \
  --project ece9016group10
```

**3. Verify cluster access:**
```bash
kubectl get nodes
kubectl get pods
```
You should see 3 nodes and prod/dev pods.

**4. Make scripts executable (one-time):**
```bash
chmod +x scripts/*.sh
```

---

## Scripts Overview

| Script | What it demonstrates | Destructive? |
|---|---|---|
| `demo-pod-placement.sh` | Anti-affinity: pods on separate nodes | No |
| `demo-load-balancing.sh` | LB distributes 10 requests across both pods | No |
| `demo-self-healing.sh` | Kubernetes recreates a deleted pod automatically | **Yes! Deletes one pod** |
| `demo-rolling-update.sh` | Zero-downtime rolling restart | No (restarts pods gracefully) |

### Recommended Presentation Order

1. `demo-pod-placement.sh` — sets the scene (we have 2 web pods, 1 db pod, all on separate nodes)
2. `demo-load-balancing.sh` — shows traffic being distributed (follow up by clicking ⚡ Simulate Users in the app as admin)
3. `demo-self-healing.sh` — the "what happens when a pod dies" moment
4. `demo-rolling-update.sh` — zero-downtime deploy, good closer

### Browser Demo (admin only)

The **⚡ Simulate Users** panel in the web app fires 50 concurrent requests and shows a live hit tally per pod. To see it:
- Must be logged in with an email listed in the `ADMIN_EMAILS` environment variable
- Scroll to the bottom of the main flashcard page
- Click the button and watch the tally (`prod-web-abc: 26 hits | prod-web-xyz: 24 hits`)

> If the panel is not visible, `ADMIN_EMAILS` was not set at deploy time. Probs messed up! Need to re-deploy with our taeam's admin email in that env var.

---

## Running the Scripts

**Always invoke with `bash` explicitly** to ensure full bash feature support:

```bash
bash scripts/demo-pod-placement.sh
bash scripts/demo-load-balancing.sh
bash scripts/demo-self-healing.sh
bash scripts/demo-rolling-update.sh
```

---

## Troubleshooting

### `gcloud: command not found`
Install the Google Cloud SDK: https://cloud.google.com/sdk/docs/install

### `kubectl: command not found`
```bash
gcloud components install kubectl
```

### `error: You must be logged in to the server`
Your kubeconfig is stale or pointing at the wrong cluster. Re-run:
```bash
gcloud container clusters get-credentials ece9016-cluster \
  --region us-central1 \
  --project ece9016group10
```

### `(gcloud.auth) Your credentials are invalid`
Re-authenticate:
```bash
gcloud auth login
gcloud auth application-default login
```

### `Could not resolve external IP from prod-web-service`
The LoadBalancer IP is not yet assigned or the service is not deployed. Check:
```bash
kubectl get svc prod-web-service
```
If `EXTERNAL-IP` shows `<pending>`, wait 1–2 minutes for GCP to assign it.

### `curl` returns connection refused or times out
The external IP is correct but the pods are not ready. Check:
```bash
kubectl get pods
kubectl logs deployment/prod-web
```

### `demo-self-healing.sh` — pod not recreating
If the Deployment has `replicas: 1` in prod you won't see HA. Confirm you're targeting `prod-web` (2 replicas) not `dev-web` (1 replica):
```bash
kubectl get deployment prod-web -o jsonpath='{.spec.replicas}'
```
Should output `2`.

### `demo-rolling-update.sh` — shows errors during rollout
Some errors during the brief drain window are normal if the ping interval is very short. The rolling update strategy (`maxUnavailable: 1`) guarantees one pod is always up, but a single in-flight connection can be dropped at the moment of drain. To reduce this, increase `PING_INTERVAL` at the top of the script or lower the rollout speed.

### `declare: -A: invalid option` or similar bash syntax errors
The script is being run with `sh` instead of `bash`. Always invoke with `bash` explicitly:
```bash
bash scripts/demo-load-balancing.sh
```
Do NOT use `./demo-load-balancing.sh` or `sh demo-load-balancing.sh`.

---

## Useful One-Liners

```bash
# Current pod state
kubectl get pods -o wide

# Watch pods in real time
kubectl get pods -w

# Tail logs from all prod-web pods
kubectl logs -l app=prod-web --all-containers --follow

# Health check (public — no auth needed)
curl -s http://$(kubectl get svc prod-web-service -o jsonpath='{.status.loadBalancer.ingress[0].ip}')/api/health | python3 -m json.tool

# Describe a pod (events, node, probes)
kubectl describe pod <pod-name>

# Check rolling update strategy
kubectl get deployment prod-web -o jsonpath='{.spec.strategy}' | python3 -m json.tool

# Check anti-affinity config
kubectl get deployment prod-web -o jsonpath='{.spec.template.spec.affinity}' | python3 -m json.tool

# Force restart DB proxy pod (to demonstrate Cloud SQL persistence)
kubectl rollout restart deployment/prod-db
kubectl rollout status deployment/prod-db
```
