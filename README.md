# Flashcard App on Google Cloud (GKE + Cloud SQL)

A cloud-native flashcard study application deployed to **Google Kubernetes Engine (GKE)** with a managed **Cloud SQL for PostgreSQL** database. The app is packaged as a single container image (React SPA + FastAPI behind Nginx) and is deployed in two environments — **development** and **production** — with a highly available production web tier.

> **Archive note:** This repository is the archive of a four-person team project. It is kept for reference, not as an actively maintained product.

## My contribution

This README focuses on the infrastructure and deployment side of the project, the part I worked:

| Area | What I worked on | Where |
|---|---|---|
| **Kubernetes manifests (YAML)** | Deployments, Services, ServiceAccount, Secrets, probes, resource limits, rolling-update strategy, pod anti-affinity for dev and prod | [`k8s/`](k8s/) |
| **GCP provisioning** | GKE cluster, Cloud SQL, Artifact Registry, Cloud Build, Secret Manager, IAM and Workload Identity | [Section 6](#6-gcp-infrastructure), [Section 7](#7-deployment-guide) |
| **Kubernetes deployment** | Secret synchronisation, apply order, image rollout/rollback, high-availability verification scripts | [`scripts/`](scripts/), [Section 8](#8-high-availability-and-verification) |

The application code under [`flashcard-app/`](flashcard-app/) was built by the team and is described here only to the extent needed to explain the architecture and deployment.

## Table of contents

1. [Overview](#1-overview)
2. [Architecture](#2-architecture)
3. [Repository layout](#3-repository-layout)
4. [Kubernetes manifests](#4-kubernetes-manifests)
5. [Configuration](#5-configuration)
6. [GCP infrastructure](#6-gcp-infrastructure)
7. [Deployment guide](#7-deployment-guide)
8. [High availability and verification](#8-high-availability-and-verification)
9. [Local development](#9-local-development)
10. [API reference](#10-api-reference)
11. [Operations, cost and teardown](#11-operations-cost-and-teardown)
12. [Security notes](#12-security-notes)
13. [Known limitations](#13-known-limitations)
14. [License](#14-license)

---

## 1. Overview

**Features**

- Google Sign-In (OAuth 2.0 / OpenID Connect); the backend verifies the Google ID token and issues its own session.
- Browse flashcards by category (`short-answer`, `command`, `fill-in-the-blank`, `true-or-false`), flip cards, and track progress within the current session.
- For `command` cards, answers are checked with a case-insensitive, whitespace-trimmed exact match.
- Optional sign-in restriction by e-mail domain and an admin allow-list.
- Admin-only **Simulate Users** panel: fires 50 concurrent requests at `/api/health` and tallies the responses per pod, making load balancing across replicas visible.
- The footer shows the hostname of the pod that served the page ("Served by: …").

**Data:** 38 seed cards in [`data/qcards.csv`](data/qcards.csv) (22 short-answer, 12 command, 2 fill-in-the-blank, 2 true-or-false). The database is read-only at runtime; there is no write API for cards and user progress is not persisted.

## 2. Architecture

### 2.1 Technology stack

| Layer | Technology |
|---|---|
| Frontend | React 19, Vite, Google Identity Services |
| Backend | Python 3.13, FastAPI, Uvicorn (2 workers), SQLAlchemy 2 (async) + asyncpg, Pydantic Settings, python-jose (HS256), google-auth |
| Web server | Nginx (static files, SPA fallback, reverse proxy), supervisord (process manager) |
| Container | Single multi-stage Docker image (Node 24 build stage → Python 3.13 runtime) |
| Database | Cloud SQL for PostgreSQL, reached through the Cloud SQL Auth Proxy |
| Orchestration | GKE (regional cluster, Workload Identity enabled) |
| Registry / build | Artifact Registry, Cloud Build |
| Secrets | Secret Manager (database password) → Kubernetes Secrets |

### 2.2 Application runtime

Each pod runs one container. supervisord starts Nginx on port 80 and Uvicorn on `127.0.0.1:8000`. Nginx serves the built React app from `/app/static` (with SPA fallback to `index.html`) and proxies `/api/`, `/auth/`, `/docs` and `/openapi.json` to Uvicorn.

![Application runtime architecture](docs/report-diagrams/01-application-runtime-architecture.png)

### 2.3 Environments

Two environments run side by side as separate Deployments and Services. The shipped manifests place both in the `default` namespace of **one** 3-node regional cluster, and both Auth Proxy pods point at the **same** Cloud SQL instance. They differ as follows:

| | Development | Production |
|---|---|---|
| Web replicas | 1 | 2 |
| `ENV` | `development` | `production` (CORS origins disabled, `Secure` session cookie) |
| Pod anti-affinity | none | required (web pods on separate nodes; DB proxy never shares a node with a web pod) |
| Update strategy | default | `RollingUpdate`, `maxSurge: 0`, `maxUnavailable: 1` |
| Secret | `dev-web-secrets` | `prod-web-secrets` |
| DB proxy service | `dev-db-service:5432` | `prod-db-service:5432` |
| Public entry point | `dev-web-service` (LoadBalancer) | `prod-web-service` (LoadBalancer) |

> The diagrams below were drawn as conceptual topologies and show the environments as separate clusters. The manifests in this repository deploy both into a single cluster; split them across clusters or namespaces if stronger isolation is required.

**Production**

![Production GKE topology](docs/report-diagrams/02-production-gke-topology.png)

**Development**

![Development GKE topology](docs/report-diagrams/03-development-gke-topology.png)

### 2.4 Authentication and data flow

1. The browser obtains a Google ID token through Google Identity Services (the OAuth client ID is baked into the frontend at build time).
2. The SPA sends the token to `POST /auth/google`.
3. The backend verifies the token with Google, applies the optional e-mail-domain restriction, and sets an **HTTP-only** `session` cookie containing a signed JWT (HS256, 8 h by default, `SameSite=Lax`, `Secure` when `ENV=production`).
4. Subsequent `/api/*` calls are authorised from the cookie; card data is read from PostgreSQL through the Auth Proxy.

![Authentication and data flow](docs/report-diagrams/04-authentication-and-data-flow.png)

### 2.5 Database connectivity

The application never connects to Cloud SQL directly. Each environment has a **Cloud SQL Auth Proxy** Deployment (`dev-db`, `prod-db`) exposed inside the cluster as a ClusterIP Service on port 5432; the web pods use `…@<env>-db-service:5432/flashcards`.

The proxy pods run under the Kubernetes ServiceAccount `app-ksa`, which is bound through **Workload Identity** to the Google service account `gke-cloudsql-sa` (role `roles/cloudsql.client`). No service-account key files are used.

Design choices worth noting:

- The proxy is a **standalone Deployment**, not a sidecar, so web pods stay stateless and the DB path has a single, shared connection endpoint per environment.
- The proxy is a single replica, so it is a single point of failure for the database path (see [Known limitations](#13-known-limitations)).

## 3. Repository layout

```text
.
├── flashcard-app/            # Application (Dockerfile, FastAPI backend, React frontend, Nginx config)
│   ├── backend/              #   main.py, config.py, auth_utils.py, database.py, models.py, routers/
│   ├── frontend/             #   React + Vite SPA
│   ├── nginx/nginx.conf
│   ├── supervisord.conf
│   ├── Dockerfile
│   └── .env-example          #   Environment variable template
├── k8s/                      # Kubernetes manifests (see Section 4)
├── scripts/                  # sync-secrets.sh and HA demo scripts
├── data/qcards.csv           # Seed data (38 cards)
└── docs/                     # architecture.md, commands.md, RepeatableInstructionsForThirdParty.md (original deployment notes), report-diagrams/
```

## 4. Kubernetes manifests

All manifests live in [`k8s/`](k8s/).

| File | Kind | Purpose |
|---|---|---|
| [`service-account.yaml`](k8s/service-account.yaml) | ServiceAccount | `app-ksa`, annotated with the Google service account for Workload Identity |
| [`dev-secrets.yaml`](k8s/dev-secrets.yaml) / [`prod-secrets.yaml`](k8s/prod-secrets.yaml) | Secret | Placeholder templates for `dev-web-secrets` / `prod-web-secrets` (see [Section 5](#5-configuration)) |
| [`dev-db.yaml`](k8s/dev-db.yaml) / [`prod-db.yaml`](k8s/prod-db.yaml) | Deployment + Service | Cloud SQL Auth Proxy and its ClusterIP Service (`dev-db-service`, `prod-db-service`) |
| [`dev-web.yaml`](k8s/dev-web.yaml) / [`prod-web.yaml`](k8s/prod-web.yaml) | Deployment | Application pods (container `web-app`) |
| [`dev-web-service.yaml`](k8s/dev-web-service.yaml) / [`prod-web-service.yaml`](k8s/prod-web-service.yaml) | Service | External `LoadBalancer`, port 80 → container port 80 |

### 4.1 Web Deployments

- **Image:** `IMAGE_URI` placeholder, replaced at deploy time with the Artifact Registry image.
- **Configuration:** `envFrom` a Secret (`dev-web-secrets` / `prod-web-secrets`) plus an explicit `ENV` variable.
- **Resources:** requests `250m` CPU / `256Mi`; limits `500m` CPU / `512Mi`.
- **Probes:** HTTP `GET /api/health` on port 80.
  - Liveness: initial delay 15 s, period 10 s, timeout 5 s, failure threshold 3.
  - Readiness: initial delay 5 s, period 5 s, timeout 3 s, failure threshold 2.
- **Production only:**
  - `replicas: 2` with **required** pod anti-affinity against `app=prod-web` on `kubernetes.io/hostname`, so the two replicas never share a node.
  - `RollingUpdate` with `maxSurge: 0` and `maxUnavailable: 1` (rationale below).

### 4.2 Cloud SQL Auth Proxy Deployments

- Image `gcr.io/cloud-sql-connectors/cloud-sql-proxy:2.11.4`, arguments `--address=0.0.0.0 --port=5432 <INSTANCE_CONNECTION_NAME>`.
- `serviceAccountName: app-ksa`.
- Hardened security context: `runAsNonRoot`, `allowPrivilegeEscalation: false`, all capabilities dropped.
- Requests `100m` / `64Mi`; limits `250m` / `128Mi`; TCP probes on 5432.
- Production proxy: required anti-affinity against `app=prod-web`, so it is scheduled on a node that hosts no production web pod.

### 4.3 Why `maxSurge: 0` and three nodes

With required anti-affinity, a surge pod during a rolling update would need a node that hosts neither a production web pod nor the production proxy. On a 3-node cluster (web on node A and B, proxy on node C) no such node exists, so the surge pod would stay `Pending` and block the rollout. Setting `maxSurge: 0, maxUnavailable: 1` makes the rollout replace one pod at a time in place, at the cost of temporarily running a single production web replica.

Consequently the production topology needs **at least three schedulable nodes**; with fewer, pods remain `Pending`.

### 4.4 Services

Both web Services are `type: LoadBalancer` (annotated `cloud.google.com/load-balancer-type: External`, `externalTrafficPolicy: Cluster`) and provision one external Google Cloud load balancer each. The database Services are `ClusterIP` only.

## 5. Configuration

Backend settings are read from environment variables (locally from `flashcard-app/.env`; in Kubernetes from the Secret via `envFrom`).

| Variable | Required | Default | Description |
|---|---|---|---|
| `DATABASE_URL` | yes | — | `postgresql+asyncpg://<user>:<password>@<host>:5432/<db>` |
| `GOOGLE_CLIENT_ID` | yes | — | OAuth 2.0 web client ID used to verify ID tokens |
| `JWT_SECRET` | yes | — | Signing key for the session JWT; use a long random value |
| `JWT_EXPIRE_HOURS` | no | `8` | Session lifetime |
| `ALLOWED_EMAIL_DOMAIN` | no | empty | If set, only this e-mail domain may sign in |
| `ADMIN_EMAILS` | no | empty | Comma-separated admin e-mails (enables the *Simulate Users* panel) |
| `ENV` | no | `development` | `production` disables CORS origins and sets the `Secure` cookie flag |

**Build-time variable:** `VITE_GOOGLE_CLIENT_ID` is passed as a Docker build argument and baked into the frontend bundle. Changing the client ID requires rebuilding the image.

**Kubernetes Secrets.** The web pods expect Secrets named `dev-web-secrets` and `prod-web-secrets` with keys `DATABASE_URL`, `GOOGLE_CLIENT_ID`, `JWT_SECRET`, `ALLOWED_EMAIL_DOMAIN`, `ADMIN_EMAILS`. Two ways to create them:

1. **Recommended — [`scripts/sync-secrets.sh`](scripts/sync-secrets.sh)** builds the Secrets from the Secret Manager entry `db-password` plus `flashcard-app/.env` (dev) or `flashcard-app/prod.env` (prod), using `kubectl create secret … --dry-run=client | kubectl apply`. If an env file is missing the script falls back to placeholder values, so make sure both files exist before running it for a real deployment.
2. Fill in the placeholders in `dev-secrets.yaml` / `prod-secrets.yaml` and apply them.

> **Never apply the Secret manifests with their placeholder values** — doing so overwrites real Secrets with dummy data. Never commit filled-in Secret manifests or `*.env` files (`flashcard-app/.gitignore` already ignores `*.env`).
>
> The database password is embedded in `DATABASE_URL`; choose a URL-safe password (or percent-encode it), because the script does not encode it.

## 6. GCP infrastructure

| Resource | Name used | Notes |
|---|---|---|
| Region | `us-central1` | Regional GKE cluster; one node per zone |
| GKE cluster | `flashcard-cluster` | `e2-medium`, 1 node per zone → 3 nodes, `--enable-ip-alias`, Workload Identity (`<PROJECT_ID>.svc.id.goog`) |
| Cloud SQL instance | `appdb` | PostgreSQL; database `flashcards`, user `postgres` |
| Artifact Registry | `flashcard-repo` | Docker repository; image `flashcard-app:<timestamp>` |
| Secret Manager | `db-password` | Database password |
| Google service account | `gke-cloudsql-sa` | `roles/cloudsql.client` on the project |
| Workload Identity binding | `<PROJECT_ID>.svc.id.goog[default/app-ksa]` | `roles/iam.workloadIdentityUser` on the Google service account |
| APIs | `container`, `sqladmin`, `secretmanager`, `artifactregistry`, `cloudbuild`, `compute`, `iam`, `servicenetworking`, `logging`, `monitoring` | Must be enabled |

Notes:

- The Cloud SQL instance is created **zonal** (no `--availability-type=REGIONAL`); high availability applies to the web tier only.
- `--disk-size=30` on the cluster avoids hitting the default 250 GB `SSD_TOTAL_GB` quota with three nodes.
- The original deployment used PostgreSQL 18 with a performance-optimised tier (`db-perf-optimized-N-8`), which is far larger than this workload needs. The deployment variables below make both configurable; a smaller tier is a cost optimisation that was not tested.

## 7. Deployment guide

> The commands below were consolidated from the project's deployment notes and the manifests in this repository, and the manifest wiring and `sed` substitutions were validated offline. They have **not** been re-run against a fresh GCP project. Run them in Cloud Shell or any shell with `gcloud`, `kubectl`, `bash` and Python 3 installed, and expect to adjust to your account's quotas.

### 7.1 Prerequisites

- A GCP project with billing enabled and the `gcloud` CLI authenticated.
- A Google OAuth consent screen and an OAuth 2.0 **Web application** client ID (see step 7.8).
- `kubectl` (with the GKE auth plugin) and `psql` available (Cloud Shell has both).

### 7.2 Set variables

```bash
export PROJECT_ID="<your-project-id>"
export REGION="us-central1"
export CLUSTER_NAME="flashcard-cluster"

export REPO_NAME="flashcard-repo"
export IMAGE_NAME="flashcard-app"
export IMAGE_TAG="$(date +%Y%m%d-%H%M%S)"
export IMAGE_URI="${REGION}-docker.pkg.dev/${PROJECT_ID}/${REPO_NAME}/${IMAGE_NAME}:${IMAGE_TAG}"

export DB_INSTANCE="appdb"
export DB_VERSION="POSTGRES_15"            # any supported PostgreSQL version
export DB_TIER="db-custom-1-3840"          # small tier; adjust to your needs
export DB_NAME="flashcards"
export DB_USER="postgres"

export GSA_NAME="gke-cloudsql-sa"
export GSA_EMAIL="${GSA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
export KSA_NAME="app-ksa"
export NAMESPACE="default"

export GOOGLE_CLIENT_ID="<your-oauth-client-id>"

gcloud config set project "$PROJECT_ID"
gcloud config set compute/region "$REGION"
```

### 7.3 Enable APIs

```bash
gcloud services enable \
  container.googleapis.com sqladmin.googleapis.com secretmanager.googleapis.com \
  artifactregistry.googleapis.com cloudbuild.googleapis.com compute.googleapis.com \
  iam.googleapis.com servicenetworking.googleapis.com logging.googleapis.com \
  monitoring.googleapis.com
```

### 7.4 Database password and Cloud SQL

```bash
# Generate a URL-safe password and store it in Secret Manager
export DB_PASSWORD="$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')"
printf '%s' "$DB_PASSWORD" | gcloud secrets create db-password --data-file=-

gcloud sql instances create "$DB_INSTANCE" \
  --database-version="$DB_VERSION" --tier="$DB_TIER" \
  --region="$REGION" --root-password="$DB_PASSWORD"
gcloud sql databases create "$DB_NAME" --instance="$DB_INSTANCE"
gcloud sql users set-password "$DB_USER" --instance="$DB_INSTANCE" --password="$DB_PASSWORD"

export INSTANCE_CONNECTION_NAME="$(gcloud sql instances describe "$DB_INSTANCE" \
  --format='value(connectionName)')"
echo "$INSTANCE_CONNECTION_NAME"        # <project>:<region>:<instance>
```

Create the schema and load the seed data:

```bash
gcloud sql connect "$DB_INSTANCE" --user="$DB_USER" --database="$DB_NAME"
```

```sql
CREATE TABLE IF NOT EXISTS qcards (
    id         SERIAL PRIMARY KEY,
    question   TEXT NOT NULL,
    answer     TEXT NOT NULL,
    category   TEXT,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

\copy qcards(question, answer, category) FROM 'data/qcards.csv' DELIMITER ',' CSV HEADER;
SELECT COUNT(*) FROM qcards;   -- expect 38
\q
```

(Run `gcloud sql connect` from the repository root so the relative CSV path resolves, or use an absolute path.)

### 7.5 Build and push the image

The OAuth client ID is required at build time for the frontend.

```bash
gcloud artifacts repositories create "$REPO_NAME" \
  --repository-format=docker --location="$REGION" || true

cd flashcard-app
gcloud builds submit --config /dev/stdin . <<EOF
steps:
- name: 'gcr.io/cloud-builders/docker'
  args: ['build', '--build-arg', 'VITE_GOOGLE_CLIENT_ID=${GOOGLE_CLIENT_ID}', '-t', '${IMAGE_URI}', '.']
images: ['${IMAGE_URI}']
EOF
cd ..
```

### 7.6 Create the GKE cluster

```bash
gcloud container clusters create "$CLUSTER_NAME" \
  --region "$REGION" \
  --num-nodes 1 \
  --machine-type e2-medium \
  --disk-size 30 \
  --workload-pool "${PROJECT_ID}.svc.id.goog" \
  --enable-ip-alias

gcloud container clusters get-credentials "$CLUSTER_NAME" --region "$REGION"
kubectl get nodes        # expect 3 Ready nodes
```

### 7.7 Workload Identity (Cloud SQL access)

```bash
gcloud iam service-accounts create "$GSA_NAME" --display-name="GKE to Cloud SQL"

gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:${GSA_EMAIL}" --role="roles/cloudsql.client"

gcloud iam service-accounts add-iam-policy-binding "$GSA_EMAIL" \
  --role="roles/iam.workloadIdentityUser" \
  --member="serviceAccount:${PROJECT_ID}.svc.id.goog[${NAMESPACE}/${KSA_NAME}]"
```

The Kubernetes ServiceAccount (`app-ksa`) and its `iam.gke.io/gcp-service-account` annotation are created from [`k8s/service-account.yaml`](k8s/service-account.yaml) in step 7.9.

### 7.8 Configure the manifests and secrets

The manifests contain deployment-specific values that must be replaced: the image (`IMAGE_URI` placeholder) and, in `dev-db.yaml`, `prod-db.yaml`, `service-account.yaml` and `scripts/sync-secrets.sh`, the GCP project / instance connection name left over from the original deployment.

```bash
# Image
sed -i "s|IMAGE_URI|${IMAGE_URI}|g" k8s/dev-web.yaml k8s/prod-web.yaml

# Cloud SQL instance connection name (the quoted <project>:<region>:<instance> argument)
sed -i -E "s|\"[a-z0-9.-]+:[a-z0-9-]+:[a-z0-9-]+\"|\"${INSTANCE_CONNECTION_NAME}\"|" \
  k8s/dev-db.yaml k8s/prod-db.yaml

# Google service account in the Workload Identity annotation
sed -i -E "s|(gke-cloudsql-sa)@[a-z0-9-]+\.iam|\1@${PROJECT_ID}.iam|" k8s/service-account.yaml

# Project used by the secret-sync script
sed -i -E "s|^PROJECT_ID=.*|PROJECT_ID=\"${PROJECT_ID}\"|" scripts/sync-secrets.sh

# Verify nothing from the original deployment or the image placeholder is left
grep -rn "IMAGE_URI" k8s/*.yaml || echo "no IMAGE_URI placeholders left"
```

Then create the OAuth/JWT settings files used by the sync script (both are git-ignored):

```bash
cp flashcard-app/.env-example flashcard-app/.env      # development values
cp flashcard-app/.env-example flashcard-app/prod.env  # production values
# Edit both: GOOGLE_CLIENT_ID, JWT_SECRET (long random), ALLOWED_EMAIL_DOMAIN, ADMIN_EMAILS.
# `.env-example` ships with a sample domain restriction and client ID — replace them.
```

### 7.9 Apply the manifests

Apply in this order: ServiceAccount → Secrets → database proxies → web → Services.

```bash
kubectl apply -f k8s/service-account.yaml
bash scripts/sync-secrets.sh all
kubectl apply -f k8s/dev-db.yaml -f k8s/prod-db.yaml
kubectl apply -f k8s/dev-web.yaml -f k8s/prod-web.yaml
kubectl apply -f k8s/dev-web-service.yaml -f k8s/prod-web-service.yaml

kubectl rollout status deployment/prod-web
kubectl get pods -o wide        # prod-web pods on different nodes; prod-db on the third
kubectl get svc                 # wait for EXTERNAL-IP on both web services
```

> `dev-secrets.yaml` and `prod-secrets.yaml` are intentionally not applied here (see [Section 5](#5-configuration)). Secrets must exist before the web Deployments are applied, otherwise the pods fail with `CreateContainerConfigError`.

Verify the production endpoint:

```bash
EXTERNAL_IP="$(kubectl get svc prod-web-service -o jsonpath='{.status.loadBalancer.ingress[0].ip}')"
curl -s "http://${EXTERNAL_IP}/api/health"      # {"status": ..., "hostname": "...", "timestamp": ...}
```

### 7.10 Authorise the load-balancer origins in Google OAuth

Google rejects bare IP addresses as JavaScript origins. Use a wildcard-DNS hostname for each external IP, and add it under **APIs & Services → Credentials → your OAuth client → Authorized JavaScript origins**:

```text
http://<EXTERNAL_IP>.nip.io
```

Open the app at that same `nip.io` URL. For local development also add `http://localhost:5173` (and `http://localhost` / `http://localhost:8080` if you test the container locally).

### 7.11 Updating and rolling back

Use a **unique image tag** for every release (re-using a tag does not trigger a rollout).

```bash
# 1. Re-run the image build from step 7.5 with a new IMAGE_TAG / IMAGE_URI
# 2. Roll out
kubectl set image deployment/dev-web  web-app="$IMAGE_URI"
kubectl set image deployment/prod-web web-app="$IMAGE_URI"
kubectl rollout status deployment/prod-web

# Roll back
kubectl rollout undo deployment/prod-web
```

After changing Secrets, restart the pods to pick them up: `kubectl rollout restart deployment/dev-web deployment/prod-web`.

## 8. High availability and verification

![Production high-availability mechanisms](docs/report-diagrams/05-production-high-availability-mechanisms.png)

| Mechanism | How it is provided |
|---|---|
| Replica redundancy | `prod-web` runs 2 replicas |
| Node-failure isolation | Required pod anti-affinity places replicas on different nodes |
| Load balancing | `LoadBalancer` Service distributes traffic across ready pods |
| Self-healing | Deployment controller recreates deleted/failed pods |
| Health gating | Readiness probe removes unready pods from the Service; liveness probe restarts hung containers |
| Safe updates | `RollingUpdate` with `maxUnavailable: 1` keeps at least one replica serving |

Demo scripts (run with `bash`, with `kubectl` pointing at the cluster):

| Script | What it demonstrates |
|---|---|
| [`scripts/demo-pod-placement.sh`](scripts/demo-pod-placement.sh) | Pods are spread across different nodes |
| [`scripts/demo-load-balancing.sh`](scripts/demo-load-balancing.sh) | 10 requests to `/api/health`, tallied per pod hostname |
| [`scripts/demo-self-healing.sh`](scripts/demo-self-healing.sh) | Deletes a `prod-web` pod; the replacement starts (about 30 s) and the service stays reachable |
| [`scripts/demo-rolling-update.sh`](scripts/demo-rolling-update.sh) | `rollout restart` while polling the endpoint every 0.75 s |

The admin **Simulate Users** panel offers the same load-balancing check from the browser. See [`scripts/README.md`](scripts/README.md) for details.

## 9. Local development

Prerequisites: Python 3.13, Node.js 22+ (Vite 8 requires a recent Node.js; the container image builds with Node 24), and a reachable PostgreSQL database (for example Cloud SQL through a locally running Cloud SQL Auth Proxy, or a local PostgreSQL with the `qcards` table loaded as in step 7.4).

```bash
cp flashcard-app/.env-example flashcard-app/.env      # then edit DATABASE_URL, GOOGLE_CLIENT_ID, JWT_SECRET

# Backend (the .env path is resolved relative to the working directory, so run from backend/)
cd flashcard-app/backend
python -m venv .venv && source .venv/bin/activate     # Windows: .venv\Scripts\activate
pip install -r requirements.txt
uvicorn main:app --reload --port 8000

# Frontend (new terminal)
cd flashcard-app/frontend
npm install
VITE_GOOGLE_CLIENT_ID=<your-client-id> npm run dev    # http://localhost:5173
```

Vite proxies `/api`, `/auth` and `/docs` to `http://localhost:8000`. Add `http://localhost:5173` to the OAuth client's authorised JavaScript origins.

Run the full container locally:

```bash
docker build -t flashcard-app --build-arg VITE_GOOGLE_CLIENT_ID=<your-client-id> flashcard-app
docker run -p 8080:80 --env-file flashcard-app/.env flashcard-app      # http://localhost:8080
```

Inside the container, `localhost` is the container itself: point `DATABASE_URL` at `host.docker.internal` (or another reachable host) instead of `localhost` when the database or proxy runs on your machine.

Ports summary:

| Context | Port | Purpose |
|---|---|---|
| Local dev | 5173 / 8000 | Vite dev server / Uvicorn |
| Container | 80 (Nginx) / 8000 (Uvicorn, loopback only) | Public / internal |
| Kubernetes | 80 → 80 (LoadBalancer), 5432 (proxy ClusterIP) | External / DB path |

## 10. API reference

Interactive docs are served at `/docs` (OpenAPI at `/openapi.json`).

| Method | Path | Auth | Description |
|---|---|---|---|
| `POST` | `/auth/google` | – | Exchange a Google ID token for a session cookie |
| `POST` | `/auth/logout` | – | Clear the session cookie |
| `GET` | `/api/me` | cookie | Current user; includes `is_admin` |
| `GET` | `/api/cards` | cookie | List cards; optional `?category=` filter |
| `GET` | `/api/cards/{id}` | cookie | Get one card |
| `GET` | `/api/categories` | cookie | List categories |
| `GET` | `/api/health` | **public** | Status, pod hostname and timestamp (used by probes and demos) |

## 11. Operations, cost and teardown

Useful commands:

```bash
kubectl get pods -o wide
kubectl logs deployment/prod-web
kubectl logs deployment/prod-db            # Cloud SQL Auth Proxy logs
kubectl describe pod <pod-name>            # scheduling / probe failures
```

**Cost.** This setup runs a 3-node GKE cluster, two external load balancers and a Cloud SQL instance continuously. Tear down when not in use.

```bash
kubectl delete -f k8s/dev-web-service.yaml -f k8s/prod-web-service.yaml   # release load balancers first
kubectl delete -f k8s/dev-web.yaml -f k8s/prod-web.yaml -f k8s/dev-db.yaml -f k8s/prod-db.yaml
kubectl delete secret dev-web-secrets prod-web-secrets
gcloud container clusters delete "$CLUSTER_NAME" --region "$REGION"
gcloud sql instances delete "$DB_INSTANCE"
gcloud artifacts repositories delete "$REPO_NAME" --location="$REGION"
gcloud secrets delete db-password
gcloud iam service-accounts delete "$GSA_EMAIL"
```

## 12. Security notes

- Session cookie is HTTP-only and `SameSite=Lax`; it is `Secure` when `ENV=production`.
- No service-account keys: database access uses Workload Identity and the Cloud SQL Auth Proxy.
- The database password lives in Secret Manager and in Kubernetes Secrets (needed to build `DATABASE_URL`); the proxy container runs as non-root with all capabilities dropped.
- Keep `*.env` files and filled-in Secret manifests out of version control; rotate `JWT_SECRET` if it is ever exposed (this invalidates existing sessions).
- The OAuth client ID is public by design (it is embedded in the frontend) but should still be your own.

## 13. Known limitations

- **No TLS / Ingress.** Traffic is plain HTTP through two load balancers. Because production sets the session cookie `Secure`, browsers are expected to require HTTPS for login to persist on a non-localhost origin; front the app with an Ingress and a managed certificate for real use, and verify the cookie behaviour in your environment.
- **Single DB path.** One Cloud SQL Auth Proxy replica per environment and a zonal Cloud SQL instance; no PodDisruptionBudget or HorizontalPodAutoscaler.
- **Shared infrastructure.** Dev and prod share one cluster, namespace and database instance.
- **Rolling updates reduce capacity** to one production replica while a pod is replaced (`maxSurge: 0`).
- **Hard-coded values** from the original deployment (project ID / instance connection name) are in several manifests and in `scripts/sync-secrets.sh`; Section 7.8 shows how to replace them.
- **Repository hygiene (archive state):** a large `flashcard-app/cloud-sql-proxy` binary is committed, `.env-example` comments describe an older sidecar/Unix-socket setup that the manifests no longer use, some documents under `docs/` and `flashcard-app/` still reference the older deployment steps (`.env.example`, placeholder names, sidecar wording) and should be treated as superseded by this README, the frontend ships only a `bun.lock` while the Dockerfile installs with `npm`, and there are no automated tests or CI pipeline.
- **Container user.** Nginx and supervisord run as root inside the application container; only Uvicorn is dropped to a non-root user.

## 14. License

No license file is included in this archive; all rights remain with the original authors.
