# Repeatable Instructions

## Phase 0: OAuth Setup

### Step 0.1: Create OAuth Consent Screen

In Google Cloud Console:
- Go to: **APIs & Services → OAuth consent screen**
- Select: **External** (recommended for testing with Gmail accounts)
- Fill in:
  - App name: `ECE9016 Flashcards App`
  - User support email
  - Developer contact email
- Save and continue through all steps (scopes can remain default)

### Step 0.2: Create OAuth Client ID

- Go to: **APIs & Services → Credentials**
- Click: **Create Credentials → OAuth Client ID**
- Select:
  - Application type: Web application
  - Name: `ece9016-cloud-app`

```bash
# You will get this from the Google Cloud Console after creating the OAuth Client ID, already exists in the project so just copy it
export GOOGLE_CLIENT_ID="YOUR_GOOGLE_CLIENT_ID_HERE"
```

- Now Click on `ece9016-cloud-app` under OAuth Clients
- Under **Authorized JavaScript origins**, add:
  - `http://localhost`
  - `http://localhost:5173`
  - `http://localhost:8080`

**NOTE:** After deployment, you must also add the external IPs.

---

## Phase 1: Environment Setup

### Step 1.1: Configure Environment Variables

You'll likely need to change the bolded values in this section to:
a) Match whatever project you have chosen/are working in
b) Ensure you don't have a name conflict with other Google Cloud resources

**Core Project Settings:**
```bash
export PROJECT_ID="ece9016group10"
export REGION="us-central1"
export ZONE="us-central1-a"
```

**GKE Settings:**
```bash
export CLUSTER_NAME="ece9016-cluster"
export NODE_COUNT="1"
```

**Artifact Registry:**
```bash
export REPO_NAME="flashcard-repo"
export IMAGE_NAME="flashcard-app"
export IMAGE_TAG="$(date +%Y%m%d-%H%M%S)"
```

**Cloud SQL:**
```bash
export DB_INSTANCE="appdb"
export DB_VERSION="POSTGRES_18"
export DB_TIER="db-perf-optimized-N-8"
export DB_NAME="flashcards"
export DB_USER="postgres"
```

**Secret Manager** (Leave as `db-password`, you will configure a secret password later):
```bash
export DB_PASSWORD_SECRET="db-password"
```

**App Repository:**
```bash
export GITHUB_REPO_URL="https://github.com/Ajmain-Khan/ece9016-cloud-computing-project.git"
export APP_DIR="$HOME/ece9016-cloud-computing-project"
```

**CSV Location:**
```bash
export CSV_FILE="$APP_DIR/data/qcards.csv"
```

**App Specific Environment Variables:**
```bash
export JWT_SECRET="$(python3 - <<'PY'
import secrets
print(secrets.token_hex(32))
PY)"
export ALLOWED_EMAIL_DOMAIN=""
export ADMIN_EMAILS=""
export ENV="development"
```

### Step 1.2: GCloud Project Settings

```bash
gcloud config set project "$PROJECT_ID"
gcloud config set compute/region "$REGION"
gcloud config set compute/zone "$ZONE"
```

### Step 1.3: Enable APIs

```bash
gcloud services enable \
  container.googleapis.com \
  sqladmin.googleapis.com \
  secretmanager.googleapis.com \
  artifactregistry.googleapis.com \
  cloudbuild.googleapis.com \
  compute.googleapis.com \
  iam.googleapis.com \
  servicenetworking.googleapis.com \
  logging.googleapis.com \
  monitoring.googleapis.com
```

### Step 1.4: Setup Git & Clone Repo

```bash
git config --global user.name "ENTER_YOUR_GH_USERNAME"
git config --global user.email "YourGitEmail@YourDomain.com"
```

**Verification Step:**
```bash
git config --list
```

**Generate SSH Key** (Just press enter 3 times after inputting the next command):
```bash
ssh-keygen -t ed25519 -C "your-email@example.com"
git clone "$GITHUB_REPO_URL" "$APP_DIR"
eval "$(ssh-agent -s)"  # Start SSH Agent
ssh-add ~/.ssh/id_ed25519  # Add key
```

**Copy the output from this command (it's your key):**
```bash
cat ~/.ssh/id_ed25519.pub
```

**Next you have to go on to GitHub:**
1. Go to https://github.com/settings/keys
2. Select **New SSH key**
3. Enter Title: `Cloud Shell`
4. Paste your key
5. Click **Save**

**Test the SSH Connection:**
```bash
ssh -T git@github.com
```

You will see "GitHub does not provide shell access" but that's okay.

```bash
git clone git@github.com:Ajmain-Khan/ece9016-cloud-computing-project.git "$APP_DIR"
```

---
## Phase 2: Cloud SQL & Load Data

### Step 2.1: Create the Database Password in Secret Manager

cd "$APP_DIR"

openssl rand -base64 24 | tr -d '\n' > db_password.txt

gcloud secrets create "$DB_PASSWORD_SECRET" \
  --replication-policy="automatic" || true

gcloud secrets versions add "$DB_PASSWORD_SECRET" \
  --data-file="db_password.txt"

export DB_PASSWORD="$(gcloud secrets versions access latest --secret="$DB_PASSWORD_SECRET")"

**Now we can build the DATABASE_URL:**
```bash
export DATABASE_URL="postgresql+asyncpg://${DB_USER}:${DB_PASSWORD}@prod-db-service:5432/${DB_NAME}"
export DEV_DATABASE_URL="postgresql+asyncpg://${DB_USER}:${DB_PASSWORD}@dev-db-service:5432/${DB_NAME}"
export PROD_DATABASE_URL="postgresql+asyncpg://${DB_USER}:${DB_PASSWORD}@prod-db-service:5432/${DB_NAME}"
```

### Step 2.2: Create the Cloud SQL Postgres Instance

```bash
gcloud sql instances create "$DB_INSTANCE" \
  --database-version="$DB_VERSION" \
  --tier="$DB_TIER" \
  --region="$REGION" \
  --root-password="$DB_PASSWORD"

gcloud sql databases create "$DB_NAME" \
  --instance="$DB_INSTANCE"

gcloud sql users create "$DB_USER" \
  --instance="$DB_INSTANCE" \
  --password="$DB_PASSWORD"

export INSTANCE_CONNECTION_NAME="$(gcloud sql instances describe "$DB_INSTANCE" \
  --format='value(connectionName)')"
```

**The instance name should be something like:** `ece9016group10:us-central1:appdb`

```bash
echo "$INSTANCE_CONNECTION_NAME"
```

### Step 2.3: Load the CSV Data

**Echo the DB_PASSWORD and CSV_FILE so that you can easily copy and paste in the following commands:**
```bash
echo $DB_PASSWORD
echo $CSV_FILE
```

**Connect to the database:**
```bash
gcloud sql connect "$DB_INSTANCE" --user=postgres --database="$DB_NAME"
```

**From inside PSQL, create the table:**
```sql
CREATE TABLE IF NOT EXISTS qcards (
    id SERIAL PRIMARY KEY,
    question TEXT NOT NULL,
    answer TEXT NOT NULL,
    category TEXT,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);
```

**Now copy the data:**
```sql
\copy qcards(question, answer, category)
FROM '/home/PASTE/THE/FILE/PATH/ECHOED/ABOVE/qcards.csv'
DELIMITER ','
CSV HEADER;
```

**(Optional) Quick check to see if the data is in there:**
```sql
SELECT COUNT(*) FROM qcards;
SELECT * FROM qcards LIMIT 5;
```

**To exit PSQL type:**
```sql
\q
```

---

## Phase 3: Build Images & Create GKE

### Step 3.1: Create Artifact Registry

```bash
gcloud artifacts repositories create "$REPO_NAME" \
  --repository-format=docker \
  --location="$REGION" \
  --description="Docker repo for ECE9016 project" || true
```

**Configure Docker credentials:**
```bash
gcloud auth configure-docker "${REGION}-docker.pkg.dev"
```

You might see a warning after executing this command about credential helper entries. If you see gcloud credential helpers already registered correctly, then it's fine.

### Step 3.2: Build and Push the Application Image

```bash
cd $APP_DIR/flashcard-app
export IMAGE_URI="${REGION}-docker.pkg.dev/${PROJECT_ID}/${REPO_NAME}/${IMAGE_NAME}:${IMAGE_TAG}"
```

**IMPORTANT:** Google OAuth requires the client ID at build time for the frontend (Vite). This injects `VITE_GOOGLE_CLIENT_ID` into the frontend bundle.

```bash
gcloud builds submit \
  --config /dev/stdin . <<EOF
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

### Step 3.3: Create the GKE Cluster

```bash
gcloud container clusters create "$CLUSTER_NAME" \
  --region "$REGION" \
  --num-nodes 1 \
  --machine-type "e2-medium" \
  --disk-size=30 \
  --workload-pool="${PROJECT_ID}.svc.id.goog" \
  --enable-ip-alias
```

**Connect kubectl:**
```bash
gcloud container clusters get-credentials "$CLUSTER_NAME" --region "$REGION"
kubectl get nodes
```

---

## Phase 4: Connect GKE to Cloud SQL

### Step 4.1: Create Service Accounts for Cloud SQL Access

```bash
export GSA_NAME="gke-cloudsql-sa"
export GSA_EMAIL="${GSA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
export KSA_NAME="app-ksa"
export NAMESPACE="default"
```

**Create a Google Service Account:**
```bash
gcloud iam service-accounts create "$GSA_NAME" \
  --display-name="GKE to Cloud SQL service account"
```

**Grant Cloud SQL Client Role to the GSA:**
```bash
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:${GSA_EMAIL}" \
  --role="roles/cloudsql.client"
```

**Create a Kubernetes Service Account** (You will get a warning about the default namespace not being declarative, it's fine):
```bash
kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -
kubectl create serviceaccount "$KSA_NAME" -n "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -
```

**Verify IAM Bindings (CRITICAL STEP):**
```bash
echo "Checking GSA roles..."
gcloud projects get-iam-policy "$PROJECT_ID" \
  --flatten="bindings[].members" \
  --filter="bindings.members:serviceAccount:$GSA_EMAIL" \
  --format="table(bindings.role)"

echo "Checking Workload Identity binding..."
gcloud iam service-accounts get-iam-policy "$GSA_EMAIL" \
  --format="table(bindings.role,bindings.members)"
```

**Bind GSA to KSA:**
```bash
gcloud iam service-accounts add-iam-policy-binding "$GSA_EMAIL" \
  --role="roles/iam.workloadIdentityUser" \
  --member="serviceAccount:${PROJECT_ID}.svc.id.goog[${NAMESPACE}/${KSA_NAME}]"

kubectl annotate serviceaccount "$KSA_NAME" \
  -n "$NAMESPACE" \
  iam.gke.io/gcp-service-account="$GSA_EMAIL" \
  --overwrite
```

---

## Phase 5: Kubernetes Deployment

### Step 5.1: Store App Configuration in Kubernetes Secret

```bash
kubectl create secret generic app-db-secret \
  -n "$NAMESPACE" \
  --from-literal=DB_USER="$DB_USER" \
  --from-literal=DB_PASSWORD="$DB_PASSWORD" \
  --from-literal=DB_NAME="$DB_NAME" \
  --from-literal=INSTANCE_CONNECTION_NAME="$INSTANCE_CONNECTION_NAME" \
  --dry-run=client -o yaml | kubectl apply -f -
```

### Step 5.2: Update YAML Placeholders

```bash
cd "$APP_DIR/k8s"
```

**Verify all of your variables are set correctly** (anything missed would probably be an empty string, except for the email variables):
```bash
echo "IMAGE_URI=${IMAGE_URI}"
echo "DEV_DATABASE_URL=${DEV_DATABASE_URL}"
echo "PROD_DATABASE_URL=${PROD_DATABASE_URL}"
echo "GOOGLE_CLIENT_ID=${GOOGLE_CLIENT_ID}"
echo "JWT_SECRET=${JWT_SECRET}"
echo "ALLOWED_EMAIL_DOMAIN=${ALLOWED_EMAIL_DOMAIN}"
echo "ADMIN_EMAILS=${ADMIN_EMAILS}"
echo "INSTANCE_CONNECTION_NAME=${INSTANCE_CONNECTION_NAME}"
echo "KSA_NAME=${KSA_NAME}"
```

**Check placeholder occurrences before replacing them:**
```bash
grep -rn --include="*.yaml" -E "IMAGE_URI|DEV_DATABASE_URL_VALUE|PROD_DATABASE_URL_VALUE|GOOGLE_CLIENT_ID_VALUE|JWT_SECRET_VALUE|ALLOWED_EMAIL_DOMAIN_VALUE|ADMIN_EMAILS_VALUE|INSTANCE_CONNECTION_NAME_VALUE|KSA_NAME" .
```

**Replace all placeholders:**
```bash
sed -i "s|IMAGE_URI|$IMAGE_URI|g" *.yaml
sed -i "s|DEV_DATABASE_URL_VALUE|$DEV_DATABASE_URL|g" dev-web.yaml
sed -i "s|PROD_DATABASE_URL_VALUE|$PROD_DATABASE_URL|g" prod-web.yaml
sed -i "s|GOOGLE_CLIENT_ID_VALUE|$GOOGLE_CLIENT_ID|g" *web.yaml
sed -i "s|JWT_SECRET_VALUE|$JWT_SECRET|g" *web.yaml
sed -i "s|ALLOWED_EMAIL_DOMAIN_VALUE|$ALLOWED_EMAIL_DOMAIN|g" *web.yaml
sed -i "s|ADMIN_EMAILS_VALUE|$ADMIN_EMAILS|g" *web.yaml
sed -i "s|INSTANCE_CONNECTION_NAME_VALUE|$INSTANCE_CONNECTION_NAME|g" *db.yaml
sed -i "s|KSA_NAME|$KSA_NAME|g" *db.yaml
```

**Verify all placeholders are gone:**
```bash
grep -rn --include="*.yaml" -E "IMAGE_URI|DEV_DATABASE_URL_VALUE|PROD_DATABASE_URL_VALUE|GOOGLE_CLIENT_ID_VALUE|JWT_SECRET_VALUE|ALLOWED_EMAIL_DOMAIN_VALUE|ADMIN_EMAILS_VALUE|INSTANCE_CONNECTION_NAME_VALUE|KSA_NAME" .
```

---

## Phase 6: Configure Google OAuth

### Step 6.3: Re-Configure Authorized Origins

- Go to: **APIs & Services → Credentials**
- Click: **Create Credentials → OAuth Client ID**
- Select:
  - Application type: Web application
  - Name: `ece9016-cloud-app`
- Under **Authorized JavaScript origins**, add the EXTERNAL IPs after:
  - `http://localhost:5173`
  - `http://localhost:8080`
  - `http://localhost`

**To get the External IPs, run:**
```bash
kubectl get svc prod-web-service
kubectl get svc dev-web-service
```

**Copy EXTERNAL-IP and add** (you need to include something like `.nip.io` because Google won't let you do this without a domain name):
- `http://136.114.27.115.nip.io`
- `http://34.27.39.122.nip.io`
