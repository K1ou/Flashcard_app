# ─────────────────────────────────────────────────────────────────────────────
# ECE 9016 Flashcard App — Multi-stage Dockerfile
#
# Stage 1 (frontend-build): Node 24 builds the React/Vite SPA.
#                           Output: /frontend/dist
#
# Stage 2 (runtime):        Python 3.13 slim + Nginx.
#                           - Nginx serves static files on port 80
#                           - Nginx reverse-proxies /api/* and /auth/* to
#                             uvicorn on localhost:8000 (internal only)
#                           - supervisord manages both processes in one container
#
# Build:   docker build -t flashcard-app .
# Run:     docker run -p 80:80 --env-file .env flashcard-app
# ─────────────────────────────────────────────────────────────────────────────


# ── Stage 1: Build React frontend ────────────────────────────────────────────
FROM node:24-slim AS frontend-build

WORKDIR /frontend

# Pass Google Client ID into the build as an ARG.
# Vite exposes env vars prefixed with VITE_ to the frontend bundle.
ARG VITE_GOOGLE_CLIENT_ID
ENV VITE_GOOGLE_CLIENT_ID=$VITE_GOOGLE_CLIENT_ID

# Copy package files first — unchanged deps skip reinstall on rebuild (layer cache).
COPY frontend/package*.json ./
RUN npm install

# Copy the rest of the frontend source and build.
COPY frontend/ .
RUN npm run build
# Output: /frontend/dist/


# ── Stage 2: Python + Nginx runtime ──────────────────────────────────────────
FROM python:3.13-slim AS runtime

# Install Nginx and supervisord.
# supervisor manages Nginx + uvicorn as two processes inside one container.
RUN apt-get update && apt-get install -y --no-install-recommends \
    nginx \
    supervisor \
  && rm -rf /var/lib/apt/lists/*

# Create a non-root user for security
RUN useradd --create-home appuser

WORKDIR /app

# Install Python dependencies.
COPY backend/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Copy backend source.
COPY backend/ .

# Copy React build into the static directory FastAPI and Nginx will both reference.
# Nginx serves these directly; FastAPI does NOT need StaticFiles mount with this setup.
COPY --from=frontend-build /frontend/dist ./static

# Copy Nginx config.
# Replaces the default Nginx site — serves /app/static and proxies /api/* /auth/*
# to uvicorn on 127.0.0.1:8000.
COPY nginx/nginx.conf /etc/nginx/sites-available/default

# Copy supervisord config.
# Defines two programs: nginx and uvicorn. Both stdout/stderr go to /dev/fd/1
# so Kubernetes log collection (kubectl logs) works normally.
COPY supervisord.conf /etc/supervisor/conf.d/supervisord.conf

# Port 80: Nginx listens here. This is what the Kubernetes Service targets.
# uvicorn listens on 127.0.0.1:8000 internally — not exposed.
EXPOSE 80

# Healthcheck for Docker (Kubernetes uses its own liveness probe via GET /api/health).
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost/api/health')"

# supervisord starts both Nginx and uvicorn.
CMD ["/usr/bin/supervisord", "-n", "-c", "/etc/supervisor/conf.d/supervisord.conf"]
