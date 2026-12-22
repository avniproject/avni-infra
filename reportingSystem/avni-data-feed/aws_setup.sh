#!/usr/bin/env bash
#
# One-time AWS setup for the staging data-feed host (avniproject/avni-data-feed#7).
#
# Provisions:
#   1. IAM role + instance profile  avni-data-feed-staging
#        AmazonSSMManagedInstanceCore (an instance with its own role no longer uses the account's
#        default host management role), ECR pull on avniproject/avni-data-feed, and
#        secretsmanager:GetSecretValue on avni-feed/staging/* (the feed's logins, read at run time).
#   2. Security group  staging-data-feed  in the staging VPC: nothing in; out only 443 and 80 to
#      anywhere (ECR, Secrets Manager, SSM; Ubuntu's apt mirrors) and 5432 to the VPC (staging-db).
#   3. EC2 instance  "staging data-feed": Ubuntu 24.04, t3.small, staging Subnet A with a public
#      address (the staging VPC has no NAT gateway), encrypted gp3 root, no key pair, IMDSv2 with
#      hop limit 2 so the feed's container on Docker's bridge network can reach the role's credentials.
#   4. The instance added to avni_circleci_instance_connect's inline policy avni-deploy-ssm-ssh, so the
#      CircleCI deploy job can reach it over Session Manager.
#   5. The instance added to the SSO permission set AvniServersNonProd (aws_staff_ssh.sh), so the
#      people in ops-servers-nonprod can `ssh avni-data-feed-staging` as on the other staging servers.
#
# Run aws_ci_setup.sh first (the ECR repository). Not idempotent: a second run stops at
# "already exists". Roll back with aws_teardown.sh.
#
# Prereqs: aws CLI v2 with admin in the avni account (118388513628), e.g. AWS_PROFILE=avni-admin; jq.
# Usage:   bash aws_setup.sh
#
set -euo pipefail

REGION=${REGION:-ap-south-1}
EXPECTED_ACCOUNT=118388513628
ENVIRONMENT=staging
NAME=avni-data-feed-staging
POLICY_NAME=avni-data-feed-staging-access
SG_NAME=staging-data-feed
INSTANCE_NAME="staging data-feed"
INSTANCE_TYPE=${INSTANCE_TYPE:-t3.small}
ROOT_VOLUME_GB=${ROOT_VOLUME_GB:-20}
VPC_ID=vpc-04cd7e2031b435de1          # staging VPC
VPC_CIDR=10.20.0.0/16                 # staging-db (10.20.1.56) lets in all of it
SUBNET_ID=subnet-030db665bbbc1d12a    # staging Subnet A, ap-south-1a, public addresses
ECR_REPO_NAME=avniproject/avni-data-feed
DEPLOY_ROLE=avni_circleci_instance_connect
DEPLOY_POLICY=avni-deploy-ssm-ssh
DEPLOY_SID=SshOverSessionManagerToDeployServers
TAGS_JSON='{Key=Project,Value=avni-data-feed},{Key=Environment,Value=staging},{Key=ManagedBy,Value=aws_setup.sh}'
TAGS="Key=Project,Value=avni-data-feed Key=Environment,Value=staging Key=ManagedBy,Value=aws_setup.sh"

log() { echo "[aws_setup] $*"; }

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
[[ "$ACCOUNT_ID" == "$EXPECTED_ACCOUNT" ]] || { log "Credentials are for account $ACCOUNT_ID, not $EXPECTED_ACCOUNT. Stopping."; exit 2; }
ECR_ARN="arn:aws:ecr:${REGION}:${ACCOUNT_ID}:repository/${ECR_REPO_NAME}"
aws ecr describe-repositories --region "$REGION" --repository-names "$ECR_REPO_NAME" > /dev/null \
  || { log "ECR repository $ECR_REPO_NAME is missing; run aws_ci_setup.sh first. Stopping."; exit 2; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# --------------------------------------------------------------------------
# 1. Instance role and profile
# --------------------------------------------------------------------------
log "Creating IAM role and instance profile $NAME..."
cat > "$work/trust.json" <<JSON
{
  "Version": "2012-10-17",
  "Statement": [
    { "Effect": "Allow", "Principal": { "Service": "ec2.amazonaws.com" }, "Action": "sts:AssumeRole" }
  ]
}
JSON
aws iam create-role --role-name "$NAME" \
  --description "The staging data-feed host: pulls the feed's image, reads avni-feed/staging/* logins" \
  --assume-role-policy-document "file://$work/trust.json" --tags $TAGS --output text > /dev/null
aws iam attach-role-policy --role-name "$NAME" \
  --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore

cat > "$work/access.json" <<JSON
{
  "Version": "2012-10-17",
  "Statement": [
    { "Sid": "EcrAuthorize", "Effect": "Allow", "Action": "ecr:GetAuthorizationToken", "Resource": "*" },
    {
      "Sid": "EcrPullAvniDataFeed",
      "Effect": "Allow",
      "Action": ["ecr:BatchCheckLayerAvailability", "ecr:GetDownloadUrlForLayer", "ecr:BatchGetImage"],
      "Resource": "${ECR_ARN}"
    },
    {
      "Sid": "ReadFeedLogins",
      "Effect": "Allow",
      "Action": "secretsmanager:GetSecretValue",
      "Resource": "arn:aws:secretsmanager:${REGION}:${ACCOUNT_ID}:secret:avni-feed/${ENVIRONMENT}/*"
    }
  ]
}
JSON
aws iam put-role-policy --role-name "$NAME" --policy-name "$POLICY_NAME" \
  --policy-document "file://$work/access.json"

aws iam create-instance-profile --instance-profile-name "$NAME" --tags $TAGS --output text > /dev/null
aws iam add-role-to-instance-profile --instance-profile-name "$NAME" --role-name "$NAME"
aws iam wait instance-profile-exists --instance-profile-name "$NAME"
# A new profile takes a few seconds before run-instances accepts it.
sleep 15

# --------------------------------------------------------------------------
# 2. Security group
# --------------------------------------------------------------------------
log "Creating security group $SG_NAME..."
SG_ID=$(aws ec2 create-security-group --region "$REGION" \
  --group-name "$SG_NAME" \
  --description "staging data-feed host: no inbound; out 443, 80, and 5432 to the VPC (managed by aws_setup.sh)" \
  --vpc-id "$VPC_ID" \
  --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$SG_NAME},$TAGS_JSON]" \
  --query GroupId --output text)
aws ec2 revoke-security-group-egress --region "$REGION" --group-id "$SG_ID" \
  --ip-permissions '[{"IpProtocol":"-1","IpRanges":[{"CidrIp":"0.0.0.0/0"}]}]' > /dev/null
aws ec2 authorize-security-group-egress --region "$REGION" --group-id "$SG_ID" --ip-permissions \
  "[{\"IpProtocol\":\"tcp\",\"FromPort\":443,\"ToPort\":443,\"IpRanges\":[{\"CidrIp\":\"0.0.0.0/0\",\"Description\":\"ECR, Secrets Manager, SSM\"}]},
    {\"IpProtocol\":\"tcp\",\"FromPort\":80,\"ToPort\":80,\"IpRanges\":[{\"CidrIp\":\"0.0.0.0/0\",\"Description\":\"Ubuntu apt mirrors\"}]},
    {\"IpProtocol\":\"tcp\",\"FromPort\":5432,\"ToPort\":5432,\"IpRanges\":[{\"CidrIp\":\"$VPC_CIDR\",\"Description\":\"staging-db\"}]}]" > /dev/null
log "  SG: $SG_ID"

# --------------------------------------------------------------------------
# 3. EC2 instance
# --------------------------------------------------------------------------
AMI=$(aws ssm get-parameter --region "$REGION" \
  --name /aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id \
  --query Parameter.Value --output text)
log "Launching $INSTANCE_NAME from $AMI..."
INSTANCE_ID=$(aws ec2 run-instances --region "$REGION" \
  --image-id "$AMI" \
  --instance-type "$INSTANCE_TYPE" \
  --subnet-id "$SUBNET_ID" \
  --associate-public-ip-address \
  --security-group-ids "$SG_ID" \
  --iam-instance-profile Name="$NAME" \
  --block-device-mappings "DeviceName=/dev/sda1,Ebs={VolumeSize=$ROOT_VOLUME_GB,VolumeType=gp3,Encrypted=true,DeleteOnTermination=true}" \
  --metadata-options "HttpTokens=required,HttpPutResponseHopLimit=2,HttpEndpoint=enabled" \
  --tag-specifications \
    "ResourceType=instance,Tags=[{Key=Name,Value=$INSTANCE_NAME},$TAGS_JSON]" \
    "ResourceType=volume,Tags=[{Key=Name,Value=$INSTANCE_NAME},$TAGS_JSON]" \
  --query 'Instances[0].InstanceId' --output text)
log "  Instance: $INSTANCE_ID"
log "  Waiting for status-ok..."
aws ec2 wait instance-status-ok --region "$REGION" --instance-ids "$INSTANCE_ID"

# --------------------------------------------------------------------------
# 4. Let the CircleCI deploy role open a session to it
# --------------------------------------------------------------------------
log "Adding $INSTANCE_ID to $DEPLOY_ROLE / $DEPLOY_POLICY..."
INSTANCE_ARN="arn:aws:ec2:${REGION}:${ACCOUNT_ID}:instance/${INSTANCE_ID}"
aws iam get-role-policy --role-name "$DEPLOY_ROLE" --policy-name "$DEPLOY_POLICY" \
  --query PolicyDocument --output json | jq . > "$work/deploy-before.json"
jq --arg sid "$DEPLOY_SID" --arg arn "$INSTANCE_ARN" '
  if ([.Statement[] | select(.Sid == $sid)] | length) != 1 then error("statement \($sid) not found") else . end
  | (.Statement[] | select(.Sid == $sid) | .Resource) |= (if index([$arn]) then . else .[:-1] + [$arn] + .[-1:] end)
' "$work/deploy-before.json" > "$work/deploy-after.json"
diff "$work/deploy-before.json" "$work/deploy-after.json" || true
aws iam put-role-policy --role-name "$DEPLOY_ROLE" --policy-name "$DEPLOY_POLICY" \
  --policy-document "file://$work/deploy-after.json"

# --------------------------------------------------------------------------
# 5. Let staff with AvniServersNonProd reach it
# --------------------------------------------------------------------------
bash "$(dirname "$0")/aws_staff_ssh.sh" add "$INSTANCE_ID"

PRIVATE_IP=$(aws ec2 describe-instances --region "$REGION" --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].PrivateIpAddress' --output text)

cat <<DONE

[aws_setup] Done.
  Instance : ${INSTANCE_ID} (${INSTANCE_NAME}), private ${PRIVATE_IP}, ap-south-1a
  Profile  : ${NAME}
  SG       : ${SG_ID} (${SG_NAME})

Next: put ${INSTANCE_ID} in configure/inventory/staging (datafeedservers), in configure/laptop/avni.conf
(avni-data-feed-staging) and in the CircleCI STAGING_deploy job of avniproject/avni-data-feed.
DONE
