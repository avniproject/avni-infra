#!/usr/bin/env bash
#
# The data feed's logins on an Avni database (avniproject/avni-data-feed#7). Staging only for now.
#
#   bash feed_logins.sh coordinator          the login avni_feed, which reads avni-etl's metadata and the
#                                            organisation's id; secret avni-feed/staging/coordinator
#   bash feed_logins.sh source <schema>      the login <schema>_feed, which may read <schema> and nothing else;
#                                            secret avni-feed/staging/source/<schema>
#   bash feed_logins.sh check [<schema>...]  what avni_feed and each <schema>_feed can read and write beyond
#                                            their grants; run it after each avni-server release (below)
#
# coordinator and source create the login if missing, give it a new password, grant what the feed needs and
# write its secret. Run again to change the password: the feed's next run reads the new secret.
#
# The password is made on this laptop and goes only to Secrets Manager. The SQL carries its SCRAM-SHA-256
# verifier, not the password; the SQL runs on the environment's app server through Session Manager, as the
# app's database login (openchs), as in configure/laptop/avni-db-person. Session Manager keeps the command,
# and so the verifier, in its history; a verifier of a 40-character random password cannot be turned back
# into it.
#
# openchs creates the logins, because on RDS it is the only admin login. Postgres then makes openchs a member
# of each login it creates, and openchs cannot give that up. avni-server's migrations grant ALL on a new
# table in public to every role openchs is a member of (V1_339_6 and later), so after an avni-server release
# the feed's logins may hold more than granted here. The feed stops a run whose source login can read or
# write outside its schema; it does not check the coordinator. `check` shows both; revoke what it lists.
#
# The SQL matches what the feed's tests set up (avni-data-feed tests/fixtures/reporting_schema.sql). Until
# avni-etl grants <schema>_feed on new tables itself (avni-etl#1), a table avni-etl adds needs
# `feed_logins.sh source <schema>` again.
#
# Prereqs: aws CLI v2 with admin in the avni account (118388513628), profile avni-admin; python3; curl.
# FEED_LOGINS_PRINT=1 prints the SQL, with a made-up verifier, and sends and writes nothing.
#
set -euo pipefail

REGION=ap-south-1
EXPECTED_ACCOUNT=118388513628
PROFILE=${AVNI_ADMIN_PROFILE:-avni-admin}
ENVIRONMENT=staging
SERVER=i-0879e9c88952968ea                                     # the staging app server
DB_HOST=staging-db.cnwnxgm8rsnb.ap-south-1.rds.amazonaws.com   # the instance's own name: the feed checks it
DB_NAME=openchs
CA_URL=https://truststore.pki.rds.amazonaws.com/ap-south-1/ap-south-1-bundle.pem
COORDINATOR=avni_feed

log() { echo "[feed_logins] $*" >&2; }
usage() { sed -n '5,11p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 64; }

# A login name is at most 63 characters, so the schema at most 58 (<schema>_feed). Names are checked here
# and so go into the SQL as they are.
schema_ok() { [[ $1 =~ ^[a-z_][a-z0-9_]{0,57}$ ]]; }

cmd=${1:-}; [ -n "$cmd" ] || usage; shift
case $cmd in
  coordinator) [ $# -eq 0 ] || usage ;;
  source) [ $# -eq 1 ] || usage
    schema_ok "$1" || { log "'$1' is not a schema name of at most 58 lower-case letters, digits and underscores"; exit 64; } ;;
  check) for s in "$@"; do schema_ok "$s" || { log "'$s' is not a schema name"; exit 64; }; done ;;
  *) usage ;;
esac

work=$(mktemp -d)
chmod 700 "$work"
trap 'rm -rf "$work"' EXIT

guard="do \$\$ begin if current_user <> 'openchs' or pg_is_in_recovery() then raise exception 'run as openchs on the primary'; end if; end \$\$;"

# What a login can do beyond the given schema (none for the coordinator), as the feed's source check sees it.
extra_access() { # <login> <its schema, or empty>
  local login=$1 own=$2
  cat <<SQL
select '$login' as login, n.nspname || '.' || c.relname as relation, p.priv as privilege
from pg_class c join pg_namespace n on n.oid = c.relnamespace
cross join (values ('SELECT'), ('INSERT'), ('UPDATE'), ('DELETE'), ('TRUNCATE')) as p(priv)
where n.nspname not in ('pg_catalog', 'information_schema') and n.nspname not like 'pg\_%'
  and c.relkind in ('r', 'v', 'm', 'p', 'f')
  and (n.nspname <> '$own' or p.priv <> 'SELECT')
  and (has_table_privilege('$login', c.oid, p.priv)
       or (p.priv = 'SELECT' and has_any_column_privilege('$login', c.oid, 'SELECT')))
  $( [ "$login" = "$COORDINATOR" ] && cat <<'EXPECTED'
  and not (p.priv = 'SELECT' and n.nspname = 'public'
           and c.relname in ('table_metadata', 'column_metadata', 'index_metadata', 'organisation', 'address_level_type'))
EXPECTED
)
union all
select '$login', 'schema ' || nspname, 'CREATE' from pg_namespace
where nspname not in ('pg_catalog', 'information_schema') and nspname not like 'pg\_%'
  and has_schema_privilege('$login', nspname, 'CREATE')
union all
select '$login', 'role ' || r, 'MEMBER'
from unnest(array['pg_read_all_data', 'pg_write_all_data', 'pg_read_server_files', 'pg_write_server_files',
                  'pg_execute_server_program']) as r
where pg_has_role('$login', r, 'MEMBER')
order by 1, 2, 3;
SQL
}

# A new password, in $work/password, and its SCRAM-SHA-256 verifier on stdout.
new_password() {
  python3 - "$work/password" <<'PY'
import base64, hashlib, hmac, os, secrets, string, sys
alphabet = string.ascii_letters + string.digits
password = "".join(secrets.choice(alphabet) for _ in range(40))
fd = os.open(sys.argv[1], os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
os.write(fd, password.encode()); os.close(fd)
salt, iterations = os.urandom(16), 4096
salted = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, iterations)
stored = hashlib.sha256(hmac.new(salted, b"Client Key", hashlib.sha256).digest()).digest()
server = hmac.new(salted, b"Server Key", hashlib.sha256).digest()
b64 = lambda b: base64.b64encode(b).decode()
print(f"SCRAM-SHA-256${iterations}:{b64(salt)}${b64(stored)}:{b64(server)}")
PY
}

case $cmd in
  coordinator) login=$COORDINATOR secret="avni-feed/$ENVIRONMENT/coordinator" ;;
  source) schema=$1 login="${1}_feed" secret="avni-feed/$ENVIRONMENT/source/$1" ;;
esac

if [ "$cmd" = check ]; then
  sql="$(extra_access "$COORDINATOR" '')"
  for s in "$@"; do sql+=$'\n'"select '${s}_feed' as login, 'exists' as relation, (exists (select from pg_roles where rolname = '${s}_feed'))::text as privilege;"$'\n'"$(extra_access "${s}_feed" "$s")"; done
else
  # shellcheck disable=SC2016  # a made-up verifier, shown as it is
  if [ -n "${FEED_LOGINS_PRINT:-}" ]; then verifier='SCRAM-SHA-256$4096:<salt>$<stored key>:<server key>'
  else verifier=$(new_password); fi
  case $cmd in
    coordinator) grants="grant usage on schema public to $login;
grant select on public.table_metadata, public.column_metadata, public.index_metadata to $login;
grant select (id, uuid, schema_name) on public.organisation to $login;
grant select (id, name, level, is_voided, organisation_id) on public.address_level_type to $login;"
      attributes="login bypassrls" ;;
    source) grants="do \$\$ begin if not exists (select from pg_namespace where nspname = '$schema') then
  raise exception 'there is no schema $schema'; end if; end \$\$;
grant usage on schema $schema to $login;
grant select on all tables in schema $schema to $login;"
      attributes="login nobypassrls" ;;
  esac
  sql="begin;
$guard
select format('create role %I', '$login') where not exists (select from pg_roles where rolname = '$login') \\gexec
alter role $login with $attributes nocreatedb nocreaterole password '$verifier';
$grants
commit;
$(extra_access "$login" "${schema:-}")"
fi

if [ -n "${FEED_LOGINS_PRINT:-}" ]; then printf '%s\n' "$sql"; exit 0; fi

aws sts get-caller-identity --profile "$PROFILE" > /dev/null 2>&1 || aws sso login --profile "$PROFILE" >&2
account=$(aws sts get-caller-identity --profile "$PROFILE" --query Account --output text)
[ "$account" = "$EXPECTED_ACCOUNT" ] || { log "profile $PROFILE is account $account, not $EXPECTED_ACCOUNT"; exit 2; }

if [ "$cmd" != check ]; then
  curl -fsS "$CA_URL" -o "$work/ca.pem"
  grep -q 'BEGIN CERTIFICATE' "$work/ca.pem" || { log "$CA_URL did not give a certificate bundle"; exit 1; }
fi

# shellcheck disable=SC2016  # expanded on the server
remote='set -uo pipefail
set -a; . /etc/avni_server_appserver.conf; set +a
DB=${OPENCHS_DATABASE_URL##*/}; DB=${DB%%\?*}
PGPASSWORD="$OPENCHS_DATABASE_PASSWORD" PGSSLMODE=require psql -h "$OPENCHS_DATABASE_HOST" -p "${OPENCHS_DATABASE_PORT:-5432}" \
  -U "$OPENCHS_DATABASE_USER" -d "$DB" -X -P pager=off -P footer=off -v ON_ERROR_STOP=1 -q -f /tmp/feed-logins.sql 2>&1 | grep -v -i password'
Q=$(printf '%s\n' "$sql" | base64 | tr -d '\n'); S=$(printf '%s\n' "$remote" | base64 | tr -d '\n')
cid=$(aws ssm send-command --profile "$PROFILE" --region $REGION --instance-ids "$SERVER" --document-name AWS-RunShellScript \
  --comment "feed_logins.sh $cmd ${schema:-}" \
  --parameters "commands=[\"echo $Q | base64 -d > /tmp/feed-logins.sql && echo $S | base64 -d > /tmp/feed-logins.sh && bash /tmp/feed-logins.sh; rm -f /tmp/feed-logins.sql /tmp/feed-logins.sh\"]" \
  --query Command.CommandId --output text)
st=Pending
for _ in $(seq 1 30); do
  st=$(aws ssm get-command-invocation --profile "$PROFILE" --region $REGION --command-id "$cid" --instance-id "$SERVER" --query Status --output text 2>/dev/null || echo Pending)
  case $st in Pending|InProgress|Delayed) sleep 2 ;; *) break ;; esac
done
out=$(aws ssm get-command-invocation --profile "$PROFILE" --region $REGION --command-id "$cid" --instance-id "$SERVER" --query StandardOutputContent --output text)
printf '%s\n' "$out"
if [ "$st" != Success ] || grep -q -E 'ERROR|FATAL' <<< "$out"; then
  log "the SQL did not finish ($st); ${secret:+$secret is unchanged; }run again"
  exit 1
fi
[ "$cmd" = check ] && exit 0

# The login now has the new password; the secret gets it. If this fails, run again: a new password is made.
python3 - "$work/password" "$work/ca.pem" "$work/secret.json" "$DB_HOST" "$DB_NAME" "$login" <<'PY'
import json, os, sys
password_file, ca_file, out, host, database, username = sys.argv[1:]
value = {"host": host, "port": 5432, "database": database, "username": username,
         "password": open(password_file).read(), "ca_pem": open(ca_file).read()}
fd = os.open(out, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
os.write(fd, json.dumps(value).encode()); os.close(fd)
PY
if aws secretsmanager describe-secret --profile "$PROFILE" --region $REGION --secret-id "$secret" > /dev/null 2>&1; then
  aws secretsmanager put-secret-value --profile "$PROFILE" --region $REGION --secret-id "$secret" \
    --secret-string "file://$work/secret.json" > /dev/null
else
  aws secretsmanager create-secret --profile "$PROFILE" --region $REGION --name "$secret" \
    --description "The data feed's $login login on $ENVIRONMENT-db (reportingSystem/avni-data-feed/feed_logins.sh)" \
    --tags Key=Project,Value=avni-data-feed Key=Environment,Value=$ENVIRONMENT \
    --secret-string "file://$work/secret.json" > /dev/null
fi
log "$login is ready; its secret is $secret"
