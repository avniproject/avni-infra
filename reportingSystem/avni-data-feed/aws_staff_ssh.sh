#!/usr/bin/env bash
#
# Let the people in ops-servers-nonprod reach the staging data-feed host the way they reach the other
# staging servers (ssh avni-data-feed-staging, see configure/laptop/avni.conf): add the instance to, or
# remove it from, the SSO permission set AvniServersNonProd, statements ShellSshAndDatabaseTunnel
# (ssm:StartSession) and PushOwnSshKeyFor60Seconds (ec2-instance-connect:SendSSHPublicKey), then
# provision the permission set so the change reaches the account.
#
# Called by aws_setup.sh (add) and aws_teardown.sh (remove). Prints the policy diff before applying it.
#
# Prereqs: aws CLI v2 with admin in the avni account, e.g. AWS_PROFILE=avni-admin; jq.
# Usage:   bash aws_staff_ssh.sh add|remove <instance id>
#
set -euo pipefail

ACTION=${1:-}; INSTANCE_ID=${2:-}
[[ ( "$ACTION" == add || "$ACTION" == remove ) && "$INSTANCE_ID" == i-* ]] \
  || { echo "usage: aws_staff_ssh.sh add|remove <instance id>" >&2; exit 2; }

REGION=${REGION:-ap-south-1}
PERMISSION_SET_NAME=AvniServersNonProd
SIDS='["ShellSshAndDatabaseTunnel","PushOwnSshKeyFor60Seconds"]'

log() { echo "[aws_staff_ssh] $*"; }

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
INSTANCE_ARN="arn:aws:ec2:${REGION}:${ACCOUNT_ID}:instance/${INSTANCE_ID}"
SSO_INSTANCE=$(aws sso-admin list-instances --query 'Instances[0].InstanceArn' --output text)
PS_ARN=""
for ps in $(aws sso-admin list-permission-sets --instance-arn "$SSO_INSTANCE" --query 'PermissionSets[]' --output text); do
  name=$(aws sso-admin describe-permission-set --instance-arn "$SSO_INSTANCE" --permission-set-arn "$ps" \
           --query PermissionSet.Name --output text)
  if [[ "$name" == "$PERMISSION_SET_NAME" ]]; then PS_ARN=$ps; break; fi
done
[[ -n "$PS_ARN" ]] || { log "Permission set $PERMISSION_SET_NAME not found. Stopping."; exit 2; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

aws sso-admin get-inline-policy-for-permission-set --instance-arn "$SSO_INSTANCE" --permission-set-arn "$PS_ARN" \
  --query InlinePolicy --output text | jq . > "$work/before.json"
# add: the ARN goes after the statement's last instance ARN, so instances stay together ahead of documents.
jq --arg action "$ACTION" --arg arn "$INSTANCE_ARN" --argjson sids "$SIDS" '
  if ([.Statement[] | select(.Sid as $s | $sids | index([$s]))] | length) != ($sids | length)
  then error("statements \($sids) not all found") else . end
  | (.Statement[] | select(.Sid as $s | $sids | index([$s])) | .Resource) |= (
      if $action == "remove" then map(select(. != $arn))
      elif index([$arn]) then .
      else (([to_entries[] | select(.value | contains(":instance/")) | .key] | max) // -1) as $i
           | .[:$i + 1] + [$arn] + .[$i + 1:]
      end)
' "$work/before.json" > "$work/after.json"

if diff "$work/before.json" "$work/after.json"; then
  log "$PERMISSION_SET_NAME already $( [[ $ACTION == add ]] && echo includes || echo excludes ) $INSTANCE_ID; nothing to do."
  exit 0
fi

log "Updating $PERMISSION_SET_NAME and provisioning it..."
aws sso-admin put-inline-policy-to-permission-set --instance-arn "$SSO_INSTANCE" --permission-set-arn "$PS_ARN" \
  --inline-policy "file://$work/after.json"
REQUEST=$(aws sso-admin provision-permission-set --instance-arn "$SSO_INSTANCE" --permission-set-arn "$PS_ARN" \
  --target-type ALL_PROVISIONED_ACCOUNTS --query PermissionSetProvisioningStatus.RequestId --output text)
for _ in $(seq 1 30); do
  status=$(aws sso-admin describe-permission-set-provisioning-status --instance-arn "$SSO_INSTANCE" \
             --provision-permission-set-request-id "$REQUEST" --query PermissionSetProvisioningStatus.Status --output text)
  [[ "$status" == IN_PROGRESS ]] || break
  sleep 5
done
[[ "$status" == SUCCEEDED ]] || { log "Provisioning ended $status (request $REQUEST)."; exit 1; }
log "Done: $PERMISSION_SET_NAME $( [[ $ACTION == add ]] && echo now includes || echo no longer includes ) $INSTANCE_ID."
