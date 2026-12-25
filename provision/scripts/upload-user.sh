#!/usr/bin/env bash
# upload-user on a fresh Cognito install: the rules server's login for CSV uploads. On existing
# installs it was made by hand. Run by a person: it connects to the database. Safe to re-run.
#
#   1. upload-user.sql, through db-bootstrap.sh's tunnel: creates the Avni user, in the shape of
#      the admin user Flyway creates, and prints its UUID.
#   2. The Cognito user, with that UUID as custom:userUUID -- avni-server matches a token to its
#      user by it -- and the password from SSM <prefix>/upload-user-password, set permanent so
#      there is no first-sign-in change. The rules server is configured with the same password,
#      so re-running keeps the two in step. A Cognito user that already exists keeps its
#      attributes, unless custom:userUUID is missing (then set) or different (then the script
#      stops: that sign-in belongs to some other Avni user).
#
#   AVNI_TOFU_DIR     the environment's OpenTofu directory (pool id, database)
#   AVNI_ENVIRONMENT  its Environment tag (which app host carries the tunnel)
#   AVNI_SSM_PREFIX   e.g. /avni/tanuhsamvit
set -euo pipefail

: "${AVNI_TOFU_DIR:?set AVNI_TOFU_DIR}" "${AVNI_ENVIRONMENT:?set AVNI_ENVIRONMENT}" "${AVNI_SSM_PREFIX:?set AVNI_SSM_PREFIX}"
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REGION="${AVNI_REGION:-ap-south-1}"
NAME=upload-user

POOL=$(tofu -chdir="$AVNI_TOFU_DIR" output -raw cognito_user_pool_id)
[ -n "$POOL" ] && [ "$POOL" != "null" ] || { echo "no Cognito user pool in $AVNI_TOFU_DIR's outputs" >&2; exit 1; }

PASSWORD=$(aws ssm get-parameter --name "$AVNI_SSM_PREFIX/upload-user-password" --with-decryption \
             --region "$REGION" --query Parameter.Value --output text)

# --- 1. The Avni user ---------------------------------------------------------------------
out=$(AVNI_DB_SQL="$HERE/upload-user.sql" AVNI_DB_RESTART_HINT=no bash "$HERE/db-bootstrap.sh")
echo "$out" | grep -v '^UPLOAD-USER-UUID ' || true
UUID=$(echo "$out" | awk '$1 == "UPLOAD-USER-UUID" { print $2 }')
[ -n "$UUID" ] || { echo "upload-user.sql gave no UUID" >&2; exit 1; }

# --- 2. The Cognito user ------------------------------------------------------------------
if current=$(aws cognito-idp admin-get-user --user-pool-id "$POOL" --username "$NAME" --region "$REGION" \
               --query "UserAttributes[?Name=='custom:userUUID'].Value | [0]" --output text 2>/dev/null); then
  if [ "$current" = "None" ] || [ -z "$current" ]; then
    aws cognito-idp admin-update-user-attributes --user-pool-id "$POOL" --username "$NAME" --region "$REGION" \
      --user-attributes "Name=custom:userUUID,Value=$UUID"
    echo "$NAME: Cognito user existed without custom:userUUID; set it"
  elif [ "$current" != "$UUID" ]; then
    echo "$NAME: the Cognito user's custom:userUUID is $current, but the Avni user's uuid is $UUID. Stopping; sort this out by hand." >&2
    exit 1
  else
    echo "$NAME: Cognito user in place"
  fi
else
  aws cognito-idp admin-create-user --user-pool-id "$POOL" --username "$NAME" --region "$REGION" \
    --message-action SUPPRESS --user-attributes "Name=custom:userUUID,Value=$UUID" >/dev/null
  echo "$NAME: Cognito user created"
fi

# The password goes to the CLI in a JSON file only this user can read, never on a command line,
# where ps would show it.
tmp=$(umask 077; mktemp "${TMPDIR:-/tmp}/upload-user.XXXXXX")
trap 'rm -f "$tmp"' EXIT
printf '%s' "$PASSWORD" | python3 -c 'import json,sys; print(json.dumps({"UserPoolId": sys.argv[1], "Username": sys.argv[2], "Password": sys.stdin.read(), "Permanent": True}))' \
  "$POOL" "$NAME" > "$tmp"
aws cognito-idp admin-set-user-password --cli-input-json "file://$tmp" --region "$REGION"
echo "$NAME: password set from SSM"

echo
echo "Done. If the rules server was configured before this ran, restart it so it signs in afresh."
