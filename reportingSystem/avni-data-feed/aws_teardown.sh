#!/usr/bin/env bash
#
# Roll back aws_setup.sh: take the instance out of avni-deploy-ssm-ssh and AvniServersNonProd, terminate it, and delete the
# security group staging-data-feed and the role and instance profile avni-data-feed-staging.
# The ECR repository and CircleCI push role are aws_ci_teardown.sh's.
#
# Usage:  bash aws_teardown.sh        # asks before deleting
#         FORCE=1 bash aws_teardown.sh
#
set -euo pipefail

REGION=${REGION:-ap-south-1}
NAME=avni-data-feed-staging
POLICY_NAME=avni-data-feed-staging-access
SG_NAME=staging-data-feed
VPC_ID=vpc-04cd7e2031b435de1
INSTANCE_NAME="staging data-feed"
DEPLOY_ROLE=avni_circleci_instance_connect
DEPLOY_POLICY=avni-deploy-ssm-ssh

log() { echo "[teardown] $*"; }

INSTANCE_IDS=$(aws ec2 describe-instances --region "$REGION" \
  --filters "Name=tag:Name,Values=$INSTANCE_NAME" "Name=tag:ManagedBy,Values=aws_setup.sh" \
            "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].InstanceId' --output text)

if [[ "${FORCE:-0}" != "1" ]]; then
  read -r -p "Terminate [${INSTANCE_IDS:-none}] and delete $SG_NAME and role/profile $NAME? [y/N] " ans
  [[ "$ans" == "y" || "$ans" == "Y" ]] || { log "Aborted."; exit 0; }
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

if [[ -n "$INSTANCE_IDS" ]]; then
  log "Removing instances from $DEPLOY_ROLE / $DEPLOY_POLICY..."
  aws iam get-role-policy --role-name "$DEPLOY_ROLE" --policy-name "$DEPLOY_POLICY" \
    --query PolicyDocument --output json | jq . > "$work/before.json"
  jq --arg ids "$INSTANCE_IDS" '
    ($ids | split("\\s+"; null) | map(select(length > 0))) as $gone
    | (.Statement[] | .Resource) |= (if type == "array"
        then map(select(. as $r | $gone | all(. as $id | $r | endswith("instance/" + $id) | not)))
        else . end)
  ' "$work/before.json" > "$work/after.json"
  diff "$work/before.json" "$work/after.json" || true
  aws iam put-role-policy --role-name "$DEPLOY_ROLE" --policy-name "$DEPLOY_POLICY" \
    --policy-document "file://$work/after.json"

  for id in $INSTANCE_IDS; do bash "$(dirname "$0")/aws_staff_ssh.sh" remove "$id"; done

  log "Terminating $INSTANCE_IDS..."
  # shellcheck disable=SC2086
  aws ec2 terminate-instances --region "$REGION" --instance-ids $INSTANCE_IDS > /dev/null
  # shellcheck disable=SC2086
  aws ec2 wait instance-terminated --region "$REGION" --instance-ids $INSTANCE_IDS
fi

SG_ID=$(aws ec2 describe-security-groups --region "$REGION" \
  --filters "Name=group-name,Values=$SG_NAME" "Name=vpc-id,Values=$VPC_ID" \
  --query 'SecurityGroups[0].GroupId' --output text)
if [[ "$SG_ID" != "None" ]]; then
  log "Deleting security group $SG_ID..."
  aws ec2 delete-security-group --region "$REGION" --group-id "$SG_ID"
fi

log "Deleting instance profile and role $NAME..."
aws iam remove-role-from-instance-profile --instance-profile-name "$NAME" --role-name "$NAME" 2>/dev/null || true
aws iam delete-instance-profile --instance-profile-name "$NAME" 2>/dev/null || true
aws iam detach-role-policy --role-name "$NAME" \
  --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore 2>/dev/null || true
aws iam delete-role-policy --role-name "$NAME" --policy-name "$POLICY_NAME" 2>/dev/null || true
aws iam delete-role --role-name "$NAME" 2>/dev/null || true

log "Done."
