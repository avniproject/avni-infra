#!/usr/bin/env bash
#
# One-time AWS setup so CircleCI can push the avni-data-feed image (avniproject/avni-data-feed#7).
#
# Provisions exactly two things:
#   1. ECR repository  avniproject/avni-data-feed  (scanOnPush, IMMUTABLE tags: a tag is a commit)
#   2. IAM role  avni-data-feed-circleci-push  (CircleCI OIDC trust + ECR push to that repository only)
#
# The role holds no credentials. A CircleCI job presents its OIDC token, STS checks it against the
# trust policy and returns credentials for about an hour. Nothing long-lived is stored in CircleCI.
# The CircleCI OIDC provider already exists in the account (avni_circleci_instance_connect uses it).
#
# The trust policy accepts only jobs of the CircleCI project avniproject/avni-data-feed. AWS cannot
# condition on CircleCI's branch claim, so "main only" is enforced by the CircleCI workflow filter.
#
# Mirrors reportingSystem/tanuh-superset/aws_ci_setup.sh, with CircleCI in place of GitHub Actions.
#
# Not idempotent: a second run stops at "already exists". Roll back with aws_ci_teardown.sh.
#
# Prereqs: aws CLI v2 with admin in the avni account (118388513628), e.g. AWS_PROFILE=avni-admin.
# Usage:   bash aws_ci_setup.sh
#
set -euo pipefail

REGION=${REGION:-ap-south-1}
EXPECTED_ACCOUNT=118388513628
ECR_REPO_NAME=avniproject/avni-data-feed
ROLE_NAME=avni-data-feed-circleci-push
POLICY_NAME=avni-data-feed-ecr-push
# CircleCI → Organization Settings → Overview, and Project Settings → Overview of avni-data-feed.
CIRCLECI_ORG_ID=6c7d35d3-e119-4d85-abfb-ddf957c07eaa
CIRCLECI_PROJECT_ID=3be52873-f6af-466b-a9dd-631a682c3d54
TAGS="Key=Project,Value=avni-data-feed Key=ManagedBy,Value=aws_ci_setup.sh"

log() { echo "[ci_setup] $*"; }

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
[[ "$ACCOUNT_ID" == "$EXPECTED_ACCOUNT" ]] || { log "Credentials are for account $ACCOUNT_ID, not $EXPECTED_ACCOUNT. Stopping."; exit 2; }

ISSUER="oidc.circleci.com/org/${CIRCLECI_ORG_ID}"
OIDC_ARN="arn:aws:iam::${ACCOUNT_ID}:oidc-provider/${ISSUER}"
aws iam get-open-id-connect-provider --open-id-connect-provider-arn "$OIDC_ARN" > /dev/null \
  || { log "CircleCI OIDC provider $OIDC_ARN is missing. Stopping."; exit 2; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# --------------------------------------------------------------------------
# 1. ECR repository
# --------------------------------------------------------------------------
log "Creating ECR repository $ECR_REPO_NAME..."
ECR_ARN=$(aws ecr create-repository --region "$REGION" \
  --repository-name "$ECR_REPO_NAME" \
  --image-scanning-configuration scanOnPush=true \
  --image-tag-mutability IMMUTABLE \
  --tags $TAGS \
  --query 'repository.repositoryArn' --output text)
log "  ECR repo: $ECR_ARN"

# --------------------------------------------------------------------------
# 2. CircleCI push role
# --------------------------------------------------------------------------
log "Creating IAM role $ROLE_NAME..."
cat > "$work/trust.json" <<JSON
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": { "Federated": "${OIDC_ARN}" },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": { "${ISSUER}:aud": "${CIRCLECI_ORG_ID}" },
        "StringLike": { "${ISSUER}:sub": "org/${CIRCLECI_ORG_ID}/project/${CIRCLECI_PROJECT_ID}/user/*" }
      }
    }
  ]
}
JSON
aws iam create-role \
  --role-name "$ROLE_NAME" \
  --description "CircleCI avniproject/avni-data-feed pushes its image to ECR" \
  --assume-role-policy-document "file://$work/trust.json" \
  --tags $TAGS \
  --output text > /dev/null

# Push to the one repository; GetAuthorizationToken has no resource-level scoping, so it must be *.
cat > "$work/ecr-push.json" <<JSON
{
  "Version": "2012-10-17",
  "Statement": [
    { "Sid": "EcrAuthorize", "Effect": "Allow", "Action": "ecr:GetAuthorizationToken", "Resource": "*" },
    {
      "Sid": "EcrPushAvniDataFeed",
      "Effect": "Allow",
      "Action": [
        "ecr:BatchCheckLayerAvailability",
        "ecr:InitiateLayerUpload",
        "ecr:UploadLayerPart",
        "ecr:CompleteLayerUpload",
        "ecr:PutImage",
        "ecr:BatchGetImage",
        "ecr:GetDownloadUrlForLayer"
      ],
      "Resource": "${ECR_ARN}"
    }
  ]
}
JSON
aws iam put-role-policy \
  --role-name "$ROLE_NAME" \
  --policy-name "$POLICY_NAME" \
  --policy-document "file://$work/ecr-push.json"

ROLE_ARN=$(aws iam get-role --role-name "$ROLE_NAME" --query 'Role.Arn' --output text)

cat <<DONE

[ci_setup] Done.
  ECR repo : ${ECR_ARN}
  Role     : ${ROLE_ARN}

The CircleCI job build_image in avniproject/avni-data-feed assumes this role with the
circleci/aws-cli orb (role_arn above, region ${REGION}). The staging host's pull permission
is granted by aws_setup.sh, on the host's own role.
DONE
