#!/bin/bash
# ─────────────────────────────────────────────────────────────────────────────
# sync-secrets.sh — Sync secrets from GCP Secret Manager to Kubernetes
#
# This script creates Kubernetes Secrets from:
#   1. GCP Secret Manager (for db-password)
#   2. Local .env files (for other secrets)
#
# Usage:
#   ./scripts/sync-secrets.sh dev     # Sync dev secrets
#   ./scripts/sync-secrets.sh prod    # Sync prod secrets
#   ./scripts/sync-secrets.sh all     # Sync both
#
# Prerequisites:
#   - gcloud CLI authenticated
#   - kubectl configured for target cluster
#   - GCP Secret Manager secret named "db-password"
# ─────────────────────────────────────────────────────────────────────────────

set -e

PROJECT_ID="ece9016group10"
NAMESPACE="default"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Get database password from GCP Secret Manager
get_db_password() {
    log_info "Fetching db-password from GCP Secret Manager..."
    if gcloud secrets describe db-password --project="$PROJECT_ID" >/dev/null 2>&1; then
        gcloud secrets versions access latest --secret="db-password" --project="$PROJECT_ID"
    else
        log_error "Secret 'db-password' not found in GCP Secret Manager"
        log_info "Create it with: echo -n 'your-password' | gcloud secrets create db-password --data-file=-"
        exit 1
    fi
}

# Sync dev secrets
sync_dev() {
    log_info "Syncing DEV secrets..."
    
    local DB_PASS=$(get_db_password)
    local ENV_FILE="flashcard-app/.env"
    
    # Check if .env exists
    if [ ! -f "$ENV_FILE" ]; then
        log_warn "$ENV_FILE not found, using placeholder values"
        local GOOGLE_CLIENT_ID="GOOGLE_CLIENT_ID_VALUE"
        local JWT_SECRET="JWT_SECRET_VALUE"
        local ALLOWED_EMAIL_DOMAIN=""
        local ADMIN_EMAILS=""
    else
        # Source the .env file to get values
        local GOOGLE_CLIENT_ID=$(grep -E "^GOOGLE_CLIENT_ID=" "$ENV_FILE" | cut -d'=' -f2- || echo "")
        local JWT_SECRET=$(grep -E "^JWT_SECRET=" "$ENV_FILE" | cut -d'=' -f2- || echo "")
        local ALLOWED_EMAIL_DOMAIN=$(grep -E "^ALLOWED_EMAIL_DOMAIN=" "$ENV_FILE" | cut -d'=' -f2- || echo "")
        local ADMIN_EMAILS=$(grep -E "^ADMIN_EMAILS=" "$ENV_FILE" | cut -d'=' -f2- || echo "")
    fi
    
    # Generate JWT secret if not set
    if [ -z "$JWT_SECRET" ]; then
        log_warn "JWT_SECRET not set, generating new one..."
        JWT_SECRET=$(python3 -c "import secrets; print(secrets.token_hex(32))")
    fi
    
    # Create Kubernetes secret
    log_info "Creating dev-web-secrets Kubernetes secret..."
    kubectl create secret generic dev-web-secrets \
        --namespace="$NAMESPACE" \
        --from-literal=DATABASE_URL="postgresql+asyncpg://postgres:${DB_PASS}@dev-db-service:5432/flashcards" \
        --from-literal=GOOGLE_CLIENT_ID="$GOOGLE_CLIENT_ID" \
        --from-literal=JWT_SECRET="$JWT_SECRET" \
        --from-literal=ALLOWED_EMAIL_DOMAIN="$ALLOWED_EMAIL_DOMAIN" \
        --from-literal=ADMIN_EMAILS="$ADMIN_EMAILS" \
        --dry-run=client -o yaml | kubectl apply -f -
    
    log_info "DEV secrets synced successfully"
}

# Sync prod secrets
sync_prod() {
    log_info "Syncing PROD secrets..."
    
    local DB_PASS=$(get_db_password)
    local ENV_FILE="flashcard-app/prod.env"
    
    # Check if prod.env exists
    if [ ! -f "$ENV_FILE" ]; then
        log_warn "$ENV_FILE not found, using placeholder values"
        local GOOGLE_CLIENT_ID="GOOGLE_CLIENT_ID_VALUE"
        local JWT_SECRET="JWT_SECRET_VALUE"
        local ALLOWED_EMAIL_DOMAIN=""
        local ADMIN_EMAILS=""
    else
        # Source the prod.env file to get values
        local GOOGLE_CLIENT_ID=$(grep -E "^GOOGLE_CLIENT_ID=" "$ENV_FILE" | cut -d'=' -f2- || echo "")
        local JWT_SECRET=$(grep -E "^JWT_SECRET=" "$ENV_FILE" | cut -d'=' -f2- || echo "")
        local ALLOWED_EMAIL_DOMAIN=$(grep -E "^ALLOWED_EMAIL_DOMAIN=" "$ENV_FILE" | cut -d'=' -f2- || echo "")
        local ADMIN_EMAILS=$(grep -E "^ADMIN_EMAILS=" "$ENV_FILE" | cut -d'=' -f2- || echo "")
    fi
    
    # Generate JWT secret if not set
    if [ -z "$JWT_SECRET" ]; then
        log_warn "JWT_SECRET not set, generating new one..."
        JWT_SECRET=$(python3 -c "import secrets; print(secrets.token_hex(32))")
    fi
    
    # Create Kubernetes secret
    log_info "Creating prod-web-secrets Kubernetes secret..."
    kubectl create secret generic prod-web-secrets \
        --namespace="$NAMESPACE" \
        --from-literal=DATABASE_URL="postgresql+asyncpg://postgres:${DB_PASS}@prod-db-service:5432/flashcards" \
        --from-literal=GOOGLE_CLIENT_ID="$GOOGLE_CLIENT_ID" \
        --from-literal=JWT_SECRET="$JWT_SECRET" \
        --from-literal=ALLOWED_EMAIL_DOMAIN="$ALLOWED_EMAIL_DOMAIN" \
        --from-literal=ADMIN_EMAILS="$ADMIN_EMAILS" \
        --dry-run=client -o yaml | kubectl apply -f -
    
    log_info "PROD secrets synced successfully"
}

# Restart deployments to pick up new secrets
restart_deployments() {
    local env=$1
    
    if [ "$env" = "dev" ]; then
        log_info "Restarting dev-web deployment..."
        kubectl rollout restart deployment/dev-web -n "$NAMESPACE"
        kubectl rollout status deployment/dev-web -n "$NAMESPACE"
    elif [ "$env" = "prod" ]; then
        log_info "Restarting prod-web deployment..."
        kubectl rollout restart deployment/prod-web -n "$NAMESPACE"
        kubectl rollout status deployment/prod-web -n "$NAMESPACE"
    fi
}

# Main
case "${1:-}" in
    dev)
        sync_dev
        log_info "To restart dev pods: kubectl rollout restart deployment/dev-web"
        ;;
    prod)
        sync_prod
        log_info "To restart prod pods: kubectl rollout restart deployment/prod-web"
        ;;
    all)
        sync_dev
        sync_prod
        log_info "To restart all pods: kubectl rollout restart deployment/dev-web deployment/prod-web"
        ;;
    *)
        echo "Usage: $0 {dev|prod|all}"
        echo ""
        echo "  dev   - Sync development secrets"
        echo "  prod  - Sync production secrets"
        echo "  all   - Sync both dev and prod secrets"
        exit 1
        ;;
esac
