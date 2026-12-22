#!/usr/bin/env bash
#
# Roll back aws_ci_setup.sh: delete the CircleCI push role and the ECR repository avniproject/avni-data-feed.
# The CircleCI OIDC provider is left in place (avni_circleci_instance_connect uses it).
#
# Usage:  bash aws_ci_teardown.sh        # asks before deleting
#         FORCE=1 bash aws_ci_teardown.sh
#
set -euo pipefail

REGION=${REGION:-ap-south-1}
ECR_REPO_NAME=avniproject/avni-data-feed
ROLE_NAME=avni-data-feed-circleci-push
POLICY_NAME=avni-data-feed-ecr-push

log() { echo "[ci_teardown] $*"; }

if [[ "${FORCE:-0}" != "1" ]]; then
  read -r -p "Delete role ${ROLE_NAME} and ECR repo ${ECR_REPO_NAME} (with its images)? [y/N] " ans
  [[ "$ans" == "y" || "$ans" == "Y" ]] || { log "Aborted."; exit 0; }
fi

log "Deleting inline policy and role $ROLE_NAME..."
aws iam delete-role-policy --role-name "$ROLE_NAME" --policy-name "$POLICY_NAME" 2>/dev/null || true
aws iam delete-role --role-name "$ROLE_NAME" 2>/dev/null || true

log "Deleting ECR repo $ECR_REPO_NAME (force: removes images)..."
aws ecr delete-repository --region "$REGION" --repository-name "$ECR_REPO_NAME" --force 2>/dev/null || true

log "Done. CircleCI OIDC provider left in place (shared)."
