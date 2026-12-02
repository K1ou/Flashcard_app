# ECE 9016 Flashcard App

Interactive flashcard app for studying cloud computing and GCP concepts.  
Built with **FastAPI + Nginx** (Python) + **React** (Vite), deployed on GKE via Kubernetes.

> **Before setting up this application:** See [`ARCHITECTURE.md`](./ARCHITECTURE.md) for the full system design, API reference, Nginx/uvicorn rationale, and Dockerfile explanation.
>
> **For production deployment:** See [`docs/RepeatableInstructionsForThirdParty.md`](../docs/RepeatableInstructionsForThirdParty.md) for the complete step-by-step GKE and Cloud SQL setup guide.

---

## Prerequisites

Make sure you have the following installed locally:

| Tool | Version | Install |
|---|---|---|
| Python | 3.13+ | [python.org](https://python.org) or [conda](https://conda.io) |
| Node.js | 24+ | [nodejs.org](https://nodejs.org) (or [bun](https://bun.sh)) |
| Docker | Latest | [docker.com](https://www.docker.com) |
| Git | Any | [git-scm.com](https://git-scm.com) |

You also need access to:
- A Cloud SQL PostgreSQL instance (ask Casey for the connection string)
- A Google OAuth 2.0 Client ID (ask the GCP teammate — created in GCP Console)

> **Note:** See [ARCHITECTURE.md](./ARCHITECTURE.md) for full Cloud SQL connection details for both local and production environments.

---

## Local Development Setup

For day-to-day development, run the backend and frontend separately (no Nginx, no Docker) for fast hot-reload iteration.

### 1. Clone the repository

```bash
git clone <repo-url>
cd flashcard-app
```

### 2. Set up environment variables

```bash
cp .env.example .env
```

Open `.env` and fill in the required values:

```bash
DATABASE_URL=postgresql+asyncpg://user:password@localhost:5432/dbname
GOOGLE_CLIENT_ID=your-client-id.apps.googleusercontent.com
JWT_SECRET=any-random-string-for-local-dev
```

> **Cloud SQL locally:** Use the [Cloud SQL Auth Proxy](https://cloud.google.com/sql/docs/postgres/sql-proxy) to connect.  
> See Section 2.5 below for detailed setup instructions.

### 2.5 Connect to Cloud SQL (Local Development)

We use a Google Cloud SQL PostgreSQL instance. For local development, use the **Cloud SQL Auth Proxy** to securely connect to the database.

**Database Details:**
- **Instance:** `appdb`
- **Database:** `flashcards`
- **Username:** `postgres`
- **Password:** `CHECK THE GOOGLE DOC CASEY SHARED`
- **Region:** `us-central1`
- **Project:** `ece9016group10`

**Setup Steps:**

1. **Install the Cloud SQL Auth Proxy:**
   https://docs.cloud.google.com/sql/docs/mysql/connect-auth-proxy#install

2. **Authenticate with GCP:**
   ```bash
   gcloud auth login
   gcloud config set project ece9016group10
   gcloud auth application-default login
   ```

3. **Start the proxy** (run in a separate terminal and keep it running):
   ```bash
   # From the flashcard-app directory
   ./cloud-sql-proxy --port 5432 ece9016group10:us-central1:appdb
   ```

   You should see: `Listening on 127.0.0.1:5432 for ece9016group10:us-central1:appdb`

4. **Update your `.env` file:**
   ```env
   DATABASE_URL=postgresql+asyncpg://postgres:<YOUR_PASSWORD>@localhost:5432/flashcards
   ```

5. **Verify the connection** (with proxy running):
   ```bash
   curl http://localhost:8000/api/health
   ```

> **Tip:** Keep the proxy terminal open while developing. The proxy creates a secure tunnel to Cloud SQL without exposing the database to the public internet.

### 3. Run the backend

**Option A: Using conda**

```bash
conda create -n flashcard-app python=3.13
conda activate flashcard-app
cd backend
pip install -r requirements.txt
uvicorn main:app --reload --port 8000
```

**Option B: Using venv**

```bash
cd backend
python -m venv venv
source venv/bin/activate      # Windows: venv\Scripts\activate
pip install -r requirements.txt
uvicorn main:app --reload --port 8000
```

Backend running at `http://localhost:8000`.  
Interactive API docs: `http://localhost:8000/docs`

### 4. Run the frontend (separate terminal)

**Using npm:**

```bash
cd frontend
npm install
npm run dev
```

**Using bun:**

```bash
cd frontend
bun install
bun run dev
```

Frontend dev server at `http://localhost:5173` with hot-reload.  
Vite proxies `/api/*` and `/auth/*` to `http://localhost:8000` automatically (see `vite.config.js`).

> **Open `http://localhost:5173` in your browser**, not `:8000`, during development.

---

## Running local dev with Docker (full stack — Nginx + uvicorn)

This replicates exactly what runs in Kubernetes: Nginx on port 80 reverse-proxying to uvicorn on localhost:8000, both managed by supervisord inside a single container.

```bash
# Build the image
docker build -t flashcard-app \
  --build-arg VITE_GOOGLE_CLIENT_ID=568110426846-gfuaonf15bgro25eletf1n54ag2oefdj.apps.googleusercontent.com .
```

Create an environment file for docker and set the database password and database url (or pass them as run arguments):
```bash
cp .env.example docker.env

# Edit docker.env and set:
# DATABASE_URL=postgresql+asyncpg://postgres:<YOUR_PASSWORD>@host.docker.internal:5432/flashcards
```

```bash
# Run it
docker run -p 80:80 --env-file docker.env flashcard-app
```

Open `http://localhost` (port 80).

```bash
# Shutdown
docker stop $(docker ps -q --filter ancestor=flashcard-app)
```

## Build & Deploy to GKE

### Image Format
```
us-central1-docker.pkg.dev/ece9016group10/flashcard-repo/flashcard-app:<tag>
```

### Build & Push

> **Platform compatibility:** GKE nodes run `linux/amd64`. Specifying `--platform linux/amd64` avoids platform mismatch errors.

**Option A: Local build (requires platform flag on ARM machines)**

```bash
# Generate timestamp tag (format: YYYYMMDD-HHMMSS)
TAG=$(date +%Y%m%d-%H%M%S)

# Build with Google Client ID (required at build time)
docker build --platform linux/amd64 \
  --build-arg VITE_GOOGLE_CLIENT_ID=<your-client-id> \
  -t us-central1-docker.pkg.dev/ece9016group10/flashcard-repo/flashcard-app:$TAG .

# Push to Artifact Registry
docker push us-central1-docker.pkg.dev/ece9016group10/flashcard-repo/flashcard-app:$TAG
```

**Option B: Cloud Build (recommended — handles platform automatically)**

```bash
TAG=$(date +%Y%m%d-%H%M%S)
IMAGE_URI=us-central1-docker.pkg.dev/ece9016group10/flashcard-repo/flashcard-app:$TAG

gcloud builds submit --config /dev/stdin . <<EOF
steps:
- name: 'gcr.io/cloud-builders/docker'
  args:
    - 'build'
    - '--build-arg'
    - 'VITE_GOOGLE_CLIENT_ID=$GOOGLE_CLIENT_ID'
    - '-t'
    - '$IMAGE_URI'
    - '.'
images:
- '$IMAGE_URI'
EOF
```

### Deploy
```bash
# Deploy with the new tag (triggers automatic rolling update)
kubectl set image deployment/prod-web web-app=us-central1-docker.pkg.dev/ece9016group10/flashcard-repo/flashcard-app:$TAG
kubectl set image deployment/dev-web web-app=us-central1-docker.pkg.dev/ece9016group10/flashcard-repo/flashcard-app:$TAG
```

**Note:** Each deployment requires a unique tag. Using the same tag (e.g., `latest`) won't trigger a rollout.

### Required Secrets
- **Build time**: `VITE_GOOGLE_CLIENT_ID` (baked into frontend)
- **Runtime** (in Kubernetes secrets): `DATABASE_URL`, `GOOGLE_CLIENT_ID`, `JWT_SECRET`

## Project Structure

```
flashcard-app/
├── backend/              # FastAPI application
│   ├── main.py           # Entry point
│   ├── routers/          # auth, cards, health endpoints
│   ├── models.py         # SQLAlchemy ORM models
│   ├── database.py       # Async DB connection
│   ├── auth_utils.py     # Google OAuth + JWT helpers
│   ├── config.py         # Pydantic env var settings
│   └── requirements.txt
├── frontend/             # React (Vite) SPA
│   ├── src/
│   │   ├── App.jsx
│   │   ├── components/
│   │   └── hooks/
│   ├── index.html
│   └── package.json
├── nginx/
│   └── nginx.conf        # Nginx reverse proxy config
├── supervisord.conf       # Runs Nginx + uvicorn in one container
├── Dockerfile            # Multi-stage build
├── .env.example          # Env var template
├── README.md             # This file
└── ARCHITECTURE.md       # Full system design doc
```

---

## Environment Variables

See `.env.example` for the full list with descriptions.

| Variable | Required | Notes |
|---|---|---|
| `DATABASE_URL` | ✅ | Ask Casey |
| `GOOGLE_CLIENT_ID` | ✅ | Ask GCP teammate |
| `JWT_SECRET` | ✅ | Any random string locally |
| `ALLOWED_EMAIL_DOMAIN` | No | Defaults to empty (any Google account) |
| `ADMIN_EMAILS` | No | Comma-separated; enables Simulate Users panel |

---

## API Endpoints

| Method | Path | Auth | Description |
|---|---|---|---|
| `GET` | `/` | No | Serves React app (via Nginx) |
| `POST` | `/auth/google` | No | Google OAuth login |
| `POST` | `/auth/logout` | No | Logout |
| `GET` | `/api/me` | ✅ | Current user |
| `GET` | `/api/cards` | ✅ | All cards (optional `?category=`) |
| `GET` | `/api/cards/{id}` | ✅ | Single card |
| `GET` | `/api/categories` | ✅ | Distinct categories |
| `GET` | `/api/health` | ✅ | Pod hostname + status |

Full interactive docs at `/docs` (proxied through Nginx to FastAPI).

