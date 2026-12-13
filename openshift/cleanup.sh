#!/usr/bin/env bash
# Removes everything deploy.sh created in the current project.
#
#   bash openshift/cleanup.sh                 # keeps the database data (PVC) and the secrets
#   DELETE_DATA=1 bash openshift/cleanup.sh   # also deletes the PVC and the secrets (all users and orders)
set -euo pipefail

oc delete pipelinerun -l tekton.dev/pipeline=slb-pipeline --ignore-not-found
oc delete pipeline/slb-pipeline task/slb-s2i-build task/slb-rollout task/slb-verify --ignore-not-found
oc delete rolebinding/slb-pipeline-edit serviceaccount/slb-pipeline --ignore-not-found
oc delete route/frontend --ignore-not-found
oc delete deployment/frontend deployment/backend deployment/database --ignore-not-found
oc delete service/frontend service/backend service/database --ignore-not-found
oc delete bc/frontend-s2i bc/backend-s2i --ignore-not-found
oc delete is/frontend-s2i is/backend-s2i --ignore-not-found
oc delete configmap/backend-config --ignore-not-found

if [ "${DELETE_DATA:-}" = "1" ]; then
  oc delete pvc/db-data secret/db-secret secret/jwt-secret --ignore-not-found
  echo "Deleted everything, including the database data and the secrets."
else
  echo "Done. Kept pvc/db-data (users and orders) and the secrets db-secret and jwt-secret."
fi
