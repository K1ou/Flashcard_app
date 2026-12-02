# Kubernetes Configuration — ECE 9016 Flashcard App

This directory contains all Kubernetes manifests for deploying the application to GKE.

For the full step-by-step deployment guide, see [`docs/RepeatableInstructionsForThirdParty.md`](../docs/RepeatableInstructionsForThirdParty.md).

---

## Files

| File | Environment | Description |
|---|---|---|
| `service-account.yaml` | Both | Kubernetes ServiceAccount with Workload Identity annotation |
| `dev-secrets.yaml` | Dev | Kubernetes Secret with environment variables for dev deployment |
| `dev-web.yaml` | Dev | Single-replica web deployment with resources, health probes |
| `dev-web-service.yaml` | Dev | LoadBalancer Service exposing the dev web pod on port 80 |
| `dev-db.yaml` | Dev | Cloud SQL Proxy deployment + ClusterIP Service (`dev-db-service:5432`) |
| `prod-secrets.yaml` | Prod | Kubernetes Secret with environment variables for prod deployment |
| `prod-web.yaml` | Prod | 2-replica web deployment with pod anti-affinity and rolling update strategy |
| `prod-web-service.yaml` | Prod | LoadBalancer Service exposing prod web pods on port 80 |
| `prod-db.yaml` | Prod | Cloud SQL Proxy deployment + ClusterIP Service (`prod-db-service:5432`); anti-affinity keeps it off web nodes |

---

## Placeholders

The YAML files contain placeholder strings that must be substituted with real values before applying. See Phase 5.2 of the deployment guide for the full `sed` commands.

| Placeholder | File(s) | Value |
|---|---|---|
| `IMAGE_URI` | `*web.yaml` | Full Artifact Registry image URI |
| `DEV_DATABASE_URL_VALUE` | `dev-secrets.yaml` | `postgresql+asyncpg://...@dev-db-service:5432/flashcards` |
| `PROD_DATABASE_URL_VALUE` | `prod-secrets.yaml` | `postgresql+asyncpg://...@prod-db-service:5432/flashcards` |
| `GOOGLE_CLIENT_ID_VALUE` | `*-secrets.yaml` | GCP OAuth 2.0 Client ID |
| `JWT_SECRET_VALUE` | `*-secrets.yaml` | Random 256-bit hex string |
| `ALLOWED_EMAIL_DOMAIN_VALUE` | `*-secrets.yaml` | e.g. `uwo.ca` or empty |
| `ADMIN_EMAILS_VALUE` | `*-secrets.yaml` | Comma-separated admin email list |

**Note:** `serviceAccountName`, Workload Identity annotation, and Cloud SQL instance connection name are now hardcoded for this project.

---

## Cloud SQL Proxy Sidecar

Instead of connecting directly to Cloud SQL, the database pods run the **Cloud SQL Auth Proxy** as the container. The proxy:

- Listens on `0.0.0.0:5432` and is exposed within the cluster as `dev-db-service` / `prod-db-service`
- Authenticates to Cloud SQL using **Workload Identity** — no passwords in the connection string
- Has readiness and liveness probes on port 5432 so Kubernetes waits for it to be ready before routing traffic

The web pods connect to it via `DATABASE_URL` pointing to the service name (e.g., `...@prod-db-service:5432/flashcards`).

---

## Workload Identity

The db pods use Workload Identity to authenticate with GCP without storing credentials:

1. **Google Service Account (GSA):** Created in GCP with `roles/cloudsql.client`
2. **Kubernetes Service Account (KSA):** Created in the cluster (`app-ksa`) and annotated to impersonate the GSA
3. **Binding:** `roles/iam.workloadIdentityUser` granted on the GSA for the KSA

The `*db.yaml` files reference the KSA via `serviceAccountName: KSA_NAME` (replaced at deploy time).
See Phase 4 of the deployment guide for setup commands.

---

## Production-Specific Patterns

### Pod Anti-Affinity

Both `prod-web.yaml` and `prod-db.yaml` use `requiredDuringSchedulingIgnoredDuringExecution` anti-affinity to guarantee pods land on separate nodes:
- No two `prod-web` pods share a node
- The `prod-db` pod won't schedule on any node running a `prod-web` pod

### Rolling Updates (`prod-web.yaml`)

```yaml
strategy:
  type: RollingUpdate
  rollingUpdate:
    maxSurge: 0        # Don't overprovision nodes
    maxUnavailable: 1  # Keep at least 1 pod serving during updates
```

---

## Security and Reliability Features

### Kubernetes Secrets

Environment variables are stored in Kubernetes Secret objects (`dev-secrets.yaml`, `prod-secrets.yaml`) rather than plaintext in deployment manifests. This:

- Separates sensitive configuration from deployment definitions
- Enables secret rotation without modifying deployments
- Follows Kubernetes security best practices

Apply secrets before deployments:
```bash
kubectl apply -f dev-secrets.yaml   # or prod-secrets.yaml
```

### Resource Requests and Limits

All containers define resource constraints to ensure proper scheduling and QoS:

```yaml
resources:
  requests:
    memory: "256Mi"
    cpu: "250m"
  limits:
    memory: "512Mi"
    cpu: "500m"
```

This prevents resource starvation and ensures Burstable QoS class.

### Health Probes

Web pods use HTTP health probes against `/api/health`:

```yaml
livenessProbe:
  httpGet:
    path: /api/health
    port: 80
  initialDelaySeconds: 15
  periodSeconds: 10

readinessProbe:
  httpGet:
    path: /api/health
    port: 80
  initialDelaySeconds: 5
  periodSeconds: 5
```

This ensures traffic only routes to healthy pods and automatic restart on app failure.

### Security Context

Cloud SQL Proxy containers run with restricted security context:

```yaml
securityContext:
  runAsNonRoot: true
  allowPrivilegeEscalation: false
  capabilities:
    drop:
      - ALL
```

This follows the principle of least privilege and reduces attack surface.

### Load Balancer Configuration

Services include explicit annotations for GCP Load Balancer:

```yaml
annotations:
  cloud.google.com/load-balancer-type: "External"
spec:
  externalTrafficPolicy: Cluster
```

`Cluster` policy enables cross-node load balancing for multi-node deployments.

---

## Architecture Diagrams

### Production Environment

```mermaid
graph TD
    User["External User"]
    LB["GCP Load Balancer<br>External IP :80"]
    Node1["Worker Node 1<br>Web Pod<br>Nginx+uvicorn :80"]
    Node2["Worker Node 2<br>Web Pod<br>Nginx+uvicorn :80"]
    Node3["Worker Node 3<br>DB Pod<br>Cloud SQL Proxy :5432"]

    User --> LB
    LB -- "round-robin" --> Node1
    LB -- "round-robin" --> Node2
    Node1 --> Node3
    Node2 --> Node3
```

### Development Environment

```mermaid
graph TD
    User["Developer"]
    LB["LoadBalancer Service<br>:80"]
    WebPod["Web Pod<br>Nginx+uvicorn :80"]
    DBPod["DB Pod<br>Cloud SQL Proxy :5432"]

    User --> LB
    LB --> WebPod
    WebPod --> DBPod
```