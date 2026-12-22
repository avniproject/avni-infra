#!/usr/bin/env bash
#
# Copies a destination's login from Tanuh's Secrets Manager into Avni's, where the data feed reads it
# (avniproject/avni-data-feed#7). Staging only for now.
#
#   bash feed_destination_secret.sh <Avni schema> <Tanuh tenant key>
#   bash feed_destination_secret.sh tanuh_uat1 tanuh_uat
#
# Reads samvit-dashboard/staging/feed-url/tenant_<key> in tanuh-staging, the URL of the tenant's database as
# tenant_<key>_feed, which samvit-program-dashboard's OpenTofu makes (infra/README.md, The feed's login).
# Writes avni-feed/staging/<Avni schema>, the secret the schema's settings file names
# (config/staging/<schema>.yaml in avni-data-feed), as the feed's login JSON, with the RDS certificate
# bundle the feed checks the server against.
#
# Run it after the dashboard's apply makes the login, and again after its password changes. Nothing is
# printed or kept: the values pass through files in a private temporary directory, removed at the end.
#
# Prereqs: aws CLI v2; profiles avni-admin (admin in 118388513628) and tanuh-staging-admin (234432913930),
# or AVNI_ADMIN_PROFILE and TANUH_PROFILE; python3; curl.
#
set -euo pipefail

REGION=ap-south-1
ENVIRONMENT=staging
AVNI_ACCOUNT=118388513628
TANUH_ACCOUNT=234432913930
AVNI_PROFILE=${AVNI_ADMIN_PROFILE:-avni-admin}
TANUH_PROFILE=${TANUH_PROFILE:-tanuh-staging-admin}
CA_URL=https://truststore.pki.rds.amazonaws.com/ap-south-1/ap-south-1-bundle.pem

log() { echo "[feed_destination_secret] $*" >&2; }

[ $# -eq 2 ] || { sed -n '6,8p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 64; }
schema=$1 tenant=$2
for name in "$schema" "$tenant"; do
  [[ $name =~ ^[a-z_][a-z0-9_]{0,57}$ ]] || { log "'$name' is not a lower-case name"; exit 64; }
done
source_secret="samvit-dashboard/$ENVIRONMENT/feed-url/tenant_$tenant"
target_secret="avni-feed/$ENVIRONMENT/$schema"

for pair in "$AVNI_PROFILE:$AVNI_ACCOUNT" "$TANUH_PROFILE:$TANUH_ACCOUNT"; do
  profile=${pair%%:*} expected=${pair##*:}
  aws sts get-caller-identity --profile "$profile" > /dev/null 2>&1 || aws sso login --profile "$profile" >&2
  account=$(aws sts get-caller-identity --profile "$profile" --query Account --output text)
  [ "$account" = "$expected" ] || { log "profile $profile is account $account, not $expected"; exit 2; }
done

work=$(mktemp -d)
chmod 700 "$work"
trap 'rm -rf "$work"' EXIT

curl -fsS "$CA_URL" -o "$work/ca.pem"
grep -q 'BEGIN CERTIFICATE' "$work/ca.pem" || { log "$CA_URL did not give a certificate bundle"; exit 1; }

(umask 077; aws secretsmanager get-secret-value --profile "$TANUH_PROFILE" --region $REGION \
  --secret-id "$source_secret" --query SecretString --output text > "$work/url")

# The URL is postgresql://<login>:<password>@<host>[:<port>]/<database>?sslmode=require; the password is
# letters and digits (samvit-program-dashboard infra/modules/samvit-dashboard/database.tf).
python3 - "$work/url" "$work/ca.pem" "$work/secret.json" "tenant_${tenant}_feed" <<'PY'
import json, os, re, sys
url_file, ca_file, out, expected_login = sys.argv[1:]
m = re.fullmatch(r"postgresql://([a-z0-9_]+):([A-Za-z0-9]+)@([a-z0-9.-]+)(?::(\d+))?/([a-z0-9_]+)(\?.*)?",
                 open(url_file).read().strip())
if not m:
    sys.exit("the secret is not a postgresql:// URL of the expected form")
username, password, host, port, database, _ = m.groups()
if username != expected_login:
    sys.exit(f"the secret is for the login {username}, not {expected_login}")
if not host.endswith(".rds.amazonaws.com"):
    sys.exit(f"the host {host} is not an RDS instance's own name, which the feed checks the certificate against")
value = {"host": host, "port": int(port or 5432), "database": database, "username": username,
         "password": password, "ca_pem": open(ca_file).read()}
fd = os.open(out, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
os.write(fd, json.dumps(value).encode()); os.close(fd)
print(f"{username} on {host}/{database}", file=sys.stderr)
PY

if aws secretsmanager describe-secret --profile "$AVNI_PROFILE" --region $REGION --secret-id "$target_secret" > /dev/null 2>&1; then
  aws secretsmanager put-secret-value --profile "$AVNI_PROFILE" --region $REGION --secret-id "$target_secret" \
    --secret-string "file://$work/secret.json" > /dev/null
else
  aws secretsmanager create-secret --profile "$AVNI_PROFILE" --region $REGION --name "$target_secret" \
    --description "The data feed's destination login for $schema, copied from Tanuh's $source_secret (feed_destination_secret.sh)" \
    --tags Key=Project,Value=avni-data-feed Key=Environment,Value=$ENVIRONMENT \
    --secret-string "file://$work/secret.json" > /dev/null
fi
log "$target_secret now holds the login from $source_secret"
