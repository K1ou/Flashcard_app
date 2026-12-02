# Architecture — ECE 9016 Cloud Computing Flashcard App

> Plz read this before touching any code or YAML.  
> **Maintainer:** AJ

---

## Table of Contents

- [Architecture — ECE 9016 Cloud Computing Flashcard App](#architecture--ece-9016-cloud-computing-flashcard-app)
  - [Table of Contents](#table-of-contents)
  - [1. Overview](#1-overview)
  - [2. Tech Stack \& Rationale](#2-tech-stack--rationale)
  - [3. Web Server Architecture: Nginx + Uvicorn](#3-web-server-architecture-nginx--uvicorn)
    - [What each process does](#what-each-process-does)
    - [Why not uvicorn alone?](#why-not-uvicorn-alone)
    - [Why not Nginx alone?](#why-not-nginx-alone)
  - [4. Component Diagram](#4-component-diagram)
    - [Application Internals (inside one container)](#application-internals-inside-one-container)
    - [Kubernetes Context (Production)](#kubernetes-context-production)
    - [Kubernetes Context (Development)](#kubernetes-context-development)
  - [5. Directory Structure](#5-directory-structure)
  - [6. API Reference](#6-api-reference)
    - [Public Routes](#public-routes)
    - [Authenticated Routes (require session cookie)](#authenticated-routes-require-session-cookie)
    - [Admin-Only Routes (frontend-gated, require session cookie + admin email)](#admin-only-routes-frontend-gated-require-session-cookie--admin-email)
  - [7. Authentication Flow](#7-authentication-flow)
  - [8. Database Schema](#8-database-schema)
  - [9. Environment Variables](#9-environment-variables)
  - [10. Dockerfile Explanation](#10-dockerfile-explanation)
  - [11. Database Connection: Local vs Kubernetes](#11-database-connection-local-vs-kubernetes)
  - [12. Load Balancer Demo Feature](#12-load-balancer-demo-feature)
  - [13. What Is Out of Scope](#13-what-is-out-of-scope)

---

## 1. Overview

A REACT + FastAPI SPA flashcard web app for studying cloud computing and GCP concepts, backed by a PostgreSQL database on Cloud SQL. The app is intentionally simple; the frontend, backend, and static assets are all served from **one Docker image** running as a **single container per Kubernetes pod**. This maps cleanly to the project's one-pod-per-node architecture. Normally I'd decouple the front and back ends, but project rubric expects a single container per pod so a monolithic architecture it is.

The application is **read-only** against the `qcards` table. No writes are made to the database by the app at runtime. We can change in future but keep it simple to start.

---

## 2. Tech Stack & Rationale

| Layer | Choice | Why |
|---|---|---|
| Web Server | **Nginx** | Reverse proxy and static file server; see Section 3 for full rationale |
| App Server | **uvicorn** (Python ASGI) | Runs FastAPI; listens internally on localhost:8000, not exposed directly |
| Backend | **FastAPI** (Python 3.13+) | Async, auto-generates OpenAPI docs at `/docs`, clean middleware for auth, faster than Flask for concurrent requests. Also I wanted to try it... Why not node.js? Because I'm not as proficient in backend dev with JS. |
| Frontend | **React** (Vite) | Built to static files, served by Nginx — no separate web server container needed |
| Process Manager | **supervisord** | Manages both Nginx and uvicorn inside the single container |
| DB Driver | **asyncpg** + **SQLAlchemy** (async) | Non-blocking Postgres queries |
| Auth | **Google OAuth 2.0** | Classmates already have Google accounts; zero extra infrastructure |
| Session | **HTTP-only JWT cookie** | Issued by FastAPI after Google token verification; never exposed to JavaScript |
| Container | **Multi-stage Docker build** | Stage 1 (Node) builds React; Stage 2 (Python + Nginx) runs the app |
| Database | **Cloud SQL (PostgreSQL 15)** | Provisioned by GCP teammate; app connects via Cloud SQL Auth Proxy sidecar in production |

---

## 3. Web Server Architecture: Nginx + Uvicorn

### What each process does

Inside the container, two processes run simultaneously managed by `supervisord`:

- **Nginx** listens on port **80** (the container's external port). It serves React static files directly for `GET /` and `/assets/*`, and reverse proxies all `/api/*` and `/auth/*` traffic to uvicorn on `localhost:8000`.
- **Uvicorn** listens on **localhost:8000** (internal only, not accessible outside the container). It runs the FastAPI application and handles all business logic, authentication, and database queries.

```
Browser
  │
  ▼ :80
Nginx
  ├── GET /            → serves /app/static/index.html directly
  ├── GET /assets/*    → serves /app/static/assets/* directly
  └── /api/*  /auth/*  → proxy_pass → uvicorn :8000 (localhost only)
                                          │
                                      FastAPI app
                                          │
                                      Cloud SQL (PostgreSQL)
```

### Why not uvicorn alone?

Why Nginx + uvicorn instead of uvicorn alone? Uvicorn alone could serve everything.
Uvicorn alone is fully capable of serving both the React static files (via FastAPI's `StaticFiles` mount) and the API. For a demo-scale application, the practical difference between this and the Nginx + uvicorn pattern is negligible — uvicorn would have handled everything without issue.

However, Nginx was chosen for two reasons:

**1. Project rubric alignment.** Purely because Section 6.1 of the evaluation criteria references use of an Nginx web server for grading. So mainly for grades and to demonstrate familiarity with standard web server tooling.

**2. Real-world correctness.** In production systems under real traffic, placing Nginx in front of an ASGI server like uvicorn provides meaningful benefits: Nginx buffers slow client connections so uvicorn workers are not tied up waiting on slow networks, it handles TLS termination more efficiently, and it serves static files without involving the Python process at all. At the scale of this project these benefits are not observable — but the architectural pattern reflects what you would actually deploy in a high-traffic production environment.

### Why not Nginx alone?

Nginx is a web server, not an application server. It cannot execute Python. All authentication, session handling, database queries, and API logic require FastAPI running on uvicorn. Nginx's role here is strictly the front door and static file server — uvicorn does everything that requires application logic. In production, Nginx also buffers slow clients and serves static files without involving the Python process.

---

## 4. Component Diagram

### Application Internals (inside one container)

```mermaid
graph TD
    Browser["Browser (React SPA)"]
    Nginx["Nginx :80"]
    Static["Static Files<br>/app/static (React build)"]
    Uvicorn["uvicorn :8000<br>(localhost only)"]
    FastAPI["FastAPI Application"]
    DB["Cloud SQL<br>PostgreSQL 15<br>qcards table"]
    Google["Google OAuth 2.0<br>Token Verification"]

    Browser -- "GET / or /assets/*" --> Nginx
    Nginx -- "serves directly" --> Static
    Browser -- "POST /auth/google\nGET /api/*" --> Nginx
    Nginx -- "proxy_pass" --> Uvicorn
    Uvicorn --> FastAPI
    FastAPI -- "verifies token" --> Google
    FastAPI -- "asyncpg SELECT" --> DB
```

### Kubernetes Context (Production)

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

### Kubernetes Context (Development)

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

---

## 5. Directory Structure

```
flashcard-app/
├── backend/
│   ├── main.py              # FastAPI app entry point
│   ├── routers/
│   │   ├── auth.py          # POST /auth/google, POST /auth/logout
│   │   ├── cards.py         # GET /api/cards, GET /api/cards/{id}, GET /api/categories
│   │   └── health.py        # GET /api/health (returns pod hostname)
│   ├── models.py            # SQLAlchemy ORM model for qcards
│   ├── database.py          # Async engine + session factory
│   ├── auth_utils.py        # Google token verification, JWT cookie helpers
│   ├── config.py            # Pydantic Settings (reads env vars)
│   └── requirements.txt
├── frontend/
│   ├── src/
│   │   ├── App.jsx
│   │   ├── components/
│   │   │   ├── FlashCard.jsx
│   │   │   ├── CategoryFilter.jsx
│   │   │   ├── ProgressBar.jsx
│   │   │   └── SimulateUsersPanel.jsx  # Admin-only
│   │   ├── hooks/
│   │   │   ├── useCards.js
│   │   │   └── useAuth.js
│   │   └── api.js           # All fetch() calls to /api/*
│   ├── index.html
│   ├── vite.config.js
│   └── package.json
├── nginx/
│   └── nginx.conf           # Nginx reverse proxy + static file config
├── supervisord.conf          # Manages Nginx + uvicorn as two processes in one container
├── Dockerfile               # Multi-stage build
├── .env.example             # All required env vars (no secrets)
├── README.md                # Local dev setup
└── ARCHITECTURE.md          # This file
```

---

## 6. API Reference

Full interactive docs are auto-generated by FastAPI at `http://localhost/docs` when running locally (via Docker), or `http://localhost:8000/docs` when running the backend directly without Nginx.

### Public Routes

| Method | Path | Auth Required | Description |
|---|---|---|---|
| `GET` | `/` | No | Serves React `index.html` (via Nginx) |
| `GET` | `/assets/*` | No | Serves React static assets (via Nginx) |
| `POST` | `/auth/google` | No | Accepts Google credential JWT, verifies it, sets session cookie |
| `POST` | `/auth/logout` | No | Clears session cookie |

### Authenticated Routes (require session cookie)

| Method | Path | Description | Response |
|---|---|---|---|
| `GET` | `/api/me` | Current user info | `{email, name, picture}` |
| `GET` | `/api/cards` | All flashcards, optional `?category=` filter | `[{id, question, answer, category}]` |
| `GET` | `/api/cards/{id}` | Single flashcard by ID | `{id, question, answer, category}` |
| `GET` | `/api/categories` | Distinct category list | `["GKE", "IAM", ...]` |
| `GET` | `/api/health` | Pod liveness + hostname | `{status, hostname, timestamp}` |

> `/api/health` is also used as the Kubernetes liveness/readiness probe endpoint.

### Admin-Only Routes (frontend-gated, require session cookie + admin email)

| Method | Path | Description |
|---|---|---|
| `GET` | `/api/health` | Same endpoint — frontend shows simulation panel only for emails in `ADMIN_EMAILS` |

> Admin access is controlled by the `ADMIN_EMAILS` env var (comma-separated list). The backend doesn't expose a separate admin endpoint (the simulate feature fires many requests to `/api/health` from the browser).

---

## 7. Authentication Flow

```mermaid
sequenceDiagram
    participant B as Browser (React)
    participant G as Google OAuth
    participant N as Nginx :80
    participant F as FastAPI (uvicorn :8000)
    participant DB as Cloud SQL

    B->>G: Load Google Identity Services JS
    G->>B: Renders "Sign in with Google" button
    B->>G: User clicks → Google login popup
    G->>B: Returns credential (signed JWT)
    B->>N: POST /auth/google {credential}
    N->>F: proxy_pass → uvicorn
    F->>G: Verify credential via google-auth library
    G->>F: Token valid → {email, name, picture, sub}
    F->>F: Check email domain or allowlist
    F->>B: Set HTTP-only session cookie (our own JWT)
    B->>N: GET /api/cards (cookie sent automatically)
    N->>F: proxy_pass → uvicorn
    F->>F: Verify session cookie
    F->>DB: SELECT * FROM qcards
    DB->>F: Rows
    F->>B: JSON response
```

**Email restriction:** Controlled by `ALLOWED_EMAIL_DOMAIN` env var (e.g. `uwo.ca`). Only emails ending in that domain can authenticate. Leave empty to allow any Google account.

---

## 8. Database Schema

Provisioned and populated by Casey. The app only reads from this table.

```sql
-- Table: public.qcards
CREATE TABLE qcards (
    id         SERIAL PRIMARY KEY,
    question   TEXT NOT NULL,
    answer     TEXT NOT NULL,
    category   TEXT NOT NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);
```

**Answer matching:** Compares user input against `answer` using case-insensitive exact match after trimming whitespace:

```python
is_correct = user_input.strip().lower() == card.answer.strip().lower()
```

No fuzzy matching or partial credit in the current scope.

---

## 9. Environment Variables

See `.env.example` for a copy-paste template. All variables are read at startup via Pydantic `Settings`.

| Variable | Required | Description | Example |
|---|---|---|---|
| `DATABASE_URL` | ✅ | Async SQLAlchemy connection string | `postgresql+asyncpg://user:pass@host:5432/dbname` |
| `GOOGLE_CLIENT_ID` | ✅ | OAuth 2.0 client ID from GCP Console | `123456789.apps.googleusercontent.com` |
| `JWT_SECRET` | ✅ | Secret for signing session JWTs | `some-random-256-bit-secret` |
| `JWT_EXPIRE_HOURS` | No | Session lifetime in hours (default: 8) | `8` |
| `ALLOWED_EMAIL_DOMAIN` | No | Restrict login to this domain (empty = any) | `uwo.ca` |
| `ADMIN_EMAILS` | No | Comma-separated list of admin emails | `aj@uwo.ca,casey@uwo.ca` |
| `ENV` | No | `development` or `production` | `production` |

**For Kubernetes Setup:** All variables must be stored as Kubernetes `Secret` objects and injected as environment variables into the web pod. Do not bake secrets into the Docker image.

> **For local development:** Use `.env` file. See [`README.md`](./README.md) Section 2 for setup.  
> **For production deployment:** See [`docs/RepeatableInstructionsForThirdParty.md`](../../docs/RepeatableInstructionsForThirdParty.md) Phase 1 for the authoritative environment variable configuration.

---

## 10. Dockerfile Explanation

The build uses **two stages** to keep the final image lean (no Node.js runtime in production):

**Stage 1 — Node:** Installs frontend dependencies from lockfile (`npm ci`), runs `npm run build`, outputs compiled React static files to `/frontend/dist`.

**Stage 2 — Python + Nginx:** Installs Python dependencies and Nginx. Copies backend source, the React build output (into `/app/static`), the Nginx reverse proxy config, and the supervisord config. Supervisord is the container's single entrypoint — it starts and supervises both Nginx and uvicorn.

```
Container starts
      │
  supervisord
  ├── nginx    (port 80 → serves static files; proxies /api/* and /auth/* to localhost:8000)
  └── uvicorn  (FastAPI on localhost:8000 — internal only, not reachable outside container)
```

**Port:** The container exposes port **80** (Nginx). The Kubernetes `Service` maps `port: 80 → targetPort: 80`.

**Why supervisord?** Docker containers expect a single foreground process. To run Nginx and uvicorn together, a lightweight process manager is required. Supervisord starts both, restarts either if it crashes, and routes both processes' logs to stdout so Kubernetes log collection works normally.

---

## 11. Database Connection: Local vs Kubernetes

The app's `DATABASE_URL` changes depending on where it runs:

| Context | How it connects | `DATABASE_URL` host |
|---|---|---|
| **Local dev** (no Docker) | [Cloud SQL Auth Proxy](https://cloud.google.com/sql/docs/postgres/sql-proxy) running locally on your machine | `localhost:5432` |
| **Local dev** (Docker) | Cloud SQL Auth Proxy on your machine; Docker uses `host.docker.internal` | `host.docker.internal:5432` |
| **Kubernetes (dev)** | Cloud SQL Proxy runs as a separate pod, exposed via Kubernetes DNS | `dev-db-service:5432` |
| **Kubernetes (prod)** | Same, separate pod per environment | `prod-db-service:5432` |

In all cases the app code is identical — only `DATABASE_URL` changes. The Cloud SQL Proxy handles authentication transparently; the app just sees a plain Postgres connection.

For Kubernetes-specific details (YAML file descriptions, placeholder substitution, Workload Identity setup, pod anti-affinity, rolling updates), see [`k8s/README.md`](../k8s/README.md).

---

## 12. Load Balancer Demo Feature

**Purpose:** Visually demonstrate during the presentation that the GCP load balancer is distributing traffic across both web pods.

**How it works:**

1. An admin user (email in `ADMIN_EMAILS`) sees a "⚡ Simulate Users" panel in the UI.
2. Clicking fires **50 concurrent `fetch('/api/health')` requests** from the browser.
3. Each response includes `hostname` — the pod's OS hostname, which Kubernetes sets to the pod name.
4. The panel renders a live tally: `web-pod-1: 24 hits | web-pod-2: 26 hits`.

This requires zero extra infrastructure — `GET /api/health` is already the liveness probe endpoint.

---

## 13. What Is Out of Scope

The following are intentionally excluded to keep delivery on schedule:

- Card creation, editing, or deletion UI
- Persistent user progress or scoring in the database
- Fuzzy/partial answer matching
- Mobile-responsive design
- Email/password authentication
- Any write operations to Cloud SQL from the app
