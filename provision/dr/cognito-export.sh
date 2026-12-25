#!/usr/bin/env bash
# Export a Cognito user pool's settings, app clients, groups, group members and users
# to a directory, then copy it to the DR bucket in Hyderabad.
#
#   provision/dr/cognito-export.sh <pool-id> <out-dir> [s3://bucket/prefix]
#
# Cognito cannot export passwords. A restore from this export brings back users,
# attributes and groups; every user then has to reset their password.
# The export holds phone numbers and email addresses: keep the directory private
# and delete it once it is in the bucket.
set -euo pipefail

POOL_ID=${1:?pool id, e.g. ap-south-1_XXXXXXXXX}
OUT=${2:?output directory}
DEST=${3:-}
REGION=${POOL_ID%%_*}

mkdir -p "$OUT"
chmod 700 "$OUT"
cd "$OUT"
umask 077

start=$(date +%s)
aws cognito-idp describe-user-pool --user-pool-id "$POOL_ID" --region "$REGION" > pool.json
for c in $(aws cognito-idp list-user-pool-clients --user-pool-id "$POOL_ID" --region "$REGION" \
             --query 'UserPoolClients[].ClientId' --output text); do
  aws cognito-idp describe-user-pool-client --user-pool-id "$POOL_ID" --client-id "$c" \
    --region "$REGION" > "client-$c.json"
done
aws cognito-idp list-groups --user-pool-id "$POOL_ID" --region "$REGION" > groups.json
for g in $(python3 -c "import json;print(' '.join(g['GroupName'] for g in json.load(open('groups.json'))['Groups']))"); do
  aws cognito-idp list-users-in-group --user-pool-id "$POOL_ID" --group-name "$g" \
    --region "$REGION" > "group-$g-members.json"
done
aws cognito-idp list-users --user-pool-id "$POOL_ID" --region "$REGION" > users.json
echo "export took $(( $(date +%s) - start ))s, users: $(python3 -c "import json;print(len(json.load(open('users.json'))['Users']))")"

if [ -n "$DEST" ]; then
  aws s3 cp . "$DEST/" --recursive --sse AES256 --only-show-errors
  echo "copied to $DEST"
fi
