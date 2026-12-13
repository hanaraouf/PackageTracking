#!/usr/bin/env bash
# Deploys PackageTracking to the current OpenShift project, in the right order.
#
#   bash openshift/deploy.sh                  # S2I: OpenShift builds the images from GitHub (default)
#   MODE=images bash openshift/deploy.sh      # use the Docker Hub images instead (no builds)
#
# Optional settings (environment variables):
#   GIT_REF      branch the S2I builds use (default: main). The branch must be pushed.
#   DB_PASSWORD  database password, used only the first time (default: random)
#   JWT_SECRET   token-signing secret, used only the first time (default: random)
#   SKIP_PIPELINE=1   do not install the pipeline definitions
#
# Safe to run again: existing secrets are kept and everything else is updated.
set -euo pipefail

cd "$(dirname "$0")/.."            # repository root
OS=openshift
MODE="${MODE:-s2i}"
GIT_REF="${GIT_REF:-main}"

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
random_value() { head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 32; }
exists() { oc get "$1" >/dev/null 2>&1; }

# Restarts a Deployment only if it was already running before this script applied it,
# so a re-run picks up new settings and images. A new Deployment starts by itself.
restart_if_existed() { if [ "$2" = "yes" ]; then oc rollout restart "deployment/$1"; fi; }

case "$MODE" in s2i|images) ;; *) echo "MODE must be s2i or images"; exit 1 ;; esac
command -v oc >/dev/null || { echo "The oc CLI is not installed (see README: Tools needed)"; exit 1; }
oc whoami >/dev/null 2>&1 || { echo "Not logged in. Run the 'oc login --token=... --server=...' command from the web console first."; exit 1; }

PROJECT=$(oc project -q)
echo "Project: $PROJECT    Mode: $MODE    Git branch for S2I: $GIT_REF"

# ---------------------------------------------------------------------------
step "1/7  Secrets"
# MongoDB sets its password only the first time it starts with an empty volume,
# so an existing secret must never be replaced.
if exists secret/db-secret; then
  echo "db-secret already exists, keeping it"
else
  oc create secret generic db-secret --from-literal=db_password="${DB_PASSWORD:-$(random_value)}"
fi
if exists secret/jwt-secret; then
  echo "jwt-secret already exists, keeping it"
else
  oc create secret generic jwt-secret --from-literal=jwt_secret="${JWT_SECRET:-$(random_value)}"
fi

# ---------------------------------------------------------------------------
step "2/7  Public Route and backend settings (CORS)"
# The Route is created first so its host name is known before the backend starts.
oc apply -f $OS/frontend/frontend-route.yaml
HOST=$(oc get route frontend -o jsonpath='{.spec.host}')
URL="https://$HOST"
oc apply -f $OS/backend/backend-configmap.yaml
# The file holds a localhost placeholder; the real value is the Route address
oc patch configmap backend-config --type=merge -p "{\"data\":{\"CORS_ORIGIN\":\"$URL\"}}"
echo "CORS_ORIGIN = $URL"

# ---------------------------------------------------------------------------
step "3/7  Database"
oc apply -f $OS/database/db-pvc.yaml \
         -f $OS/database/db-service.yaml \
         -f $OS/database/db-deployment.yaml
oc rollout status deployment/database --timeout=300s

# ---------------------------------------------------------------------------
step "4/7  Backend"
had_backend=$(exists deployment/backend && echo yes || echo no)
oc apply -f $OS/backend/backend-service.yaml
if [ "$MODE" = "s2i" ]; then
  oc apply -f $OS/backend/s2i/backend-imagestream.yaml -f $OS/backend/s2i/backend-buildconfig.yaml
  oc patch bc/backend-s2i --type=merge -p "{\"spec\":{\"source\":{\"git\":{\"ref\":\"$GIT_REF\"}}}}"
  # The image must exist before the Deployment, otherwise the pod shows ImagePullBackOff
  oc start-build backend-s2i --follow --wait
  oc apply -f $OS/backend/s2i/backend-deployment-s2i.yaml
else
  oc apply -f $OS/backend/backend-deployment.yaml
fi
restart_if_existed backend "$had_backend"
oc rollout status deployment/backend --timeout=300s

# ---------------------------------------------------------------------------
step "5/7  Frontend"
had_frontend=$(exists deployment/frontend && echo yes || echo no)
oc apply -f $OS/frontend/frontend-service.yaml
if [ "$MODE" = "s2i" ]; then
  oc apply -f $OS/frontend/s2i/frontend-imagestream.yaml -f $OS/frontend/s2i/frontend-buildconfig.yaml
  oc patch bc/frontend-s2i --type=merge -p "{\"spec\":{\"source\":{\"git\":{\"ref\":\"$GIT_REF\"}}}}"
  oc start-build frontend-s2i --follow --wait
  oc apply -f $OS/frontend/s2i/frontend-deployment-s2i.yaml
else
  oc apply -f $OS/frontend/frontend-deployment.yaml
fi
restart_if_existed frontend "$had_frontend"
oc rollout status deployment/frontend --timeout=300s

# ---------------------------------------------------------------------------
step "6/7  Pipeline (bonus)"
if [ "${SKIP_PIPELINE:-}" = "1" ]; then
  echo "Skipped"
elif oc api-resources --api-group=tekton.dev 2>/dev/null | grep -qw Pipeline; then
  oc apply -f $OS/pipeline/pipeline-rbac.yaml \
           -f $OS/pipeline/tasks.yaml \
           -f $OS/pipeline/pipeline.yaml
  echo "Installed. Run it with:  oc create -f $OS/pipeline/pipelinerun.yaml"
else
  echo "OpenShift Pipelines is not installed on this cluster, skipping"
fi

# ---------------------------------------------------------------------------
step "7/7  Check"
oc get pods
code=$(curl -sk -o /dev/null -w '%{http_code}' "$URL/healthz" 2>/dev/null || echo "---")
echo
echo "Frontend health check: $code (200 expected)"
echo
echo "App URL: $URL"
echo "Log in as admin@gmail.com / Test@1234, or register a new user."
