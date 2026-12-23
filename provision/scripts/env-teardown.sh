#!/usr/bin/env bash
# Stop, resume or destroy the load-test environment. Plan task 4.4 (issue #109).
#
# WHY THIS EXISTS
#   Running continuously the environment costs roughly USD 455/month, and it is
#   idle almost all of that time — the plan's economics assume something like 26
#   hours a month. The single largest EC2 line is the injector (m6g.xlarge,
#   ~USD 148/month), which does nothing whatsoever between runs.
#
# STOP VERSUS DESTROY, AND THE SEVEN-DAY TRAP
#   `stop` keeps the dataset on disk and resumes in minutes. It stops paying for
#   compute but keeps paying for storage — roughly USD 90/month of the 455.
#
#   `stop` IS NOT VALID FOR LONG GAPS. **A stopped RDS instance restarts itself
#   after 7 days**, silently, and then bills as if running. For anything beyond
#   about a week, capture a baseline and `destroy`; restore on the way back in.
#   `status` counts the days and says so rather than leaving you to remember.
#
# THE OVERRIDE GUARD, AND WHY HOLDS EXPIRE
#   Case 10 is a twelve-hour unattended run. A scheduled stop that fires in the
#   middle of one destroys the result and wastes the day, so `hold` exists.
#
#   Every hold carries an EXPIRY, and that is deliberate. The failure mode of
#   every override guard ever built is the hold somebody set once and forgot,
#   after which the cost control silently does nothing for a month. An expired
#   hold is ignored, and `status` shows holds that have lapsed.
#
# HOW THIS GETS SCHEDULED
#   Deliberately not wired to a scheduler here. The POLICY lives in `stop-idle`
#   below, in one place, so any trigger can call it: cron on a workstation, a
#   scheduled CI job (the natural home once task 6.4's OIDC role exists), or
#   EventBridge. Putting the policy in EventBridge instead would mean either a
#   Lambda to read the hold, or expressing "hold" as a disabled schedule — which
#   the next `tofu apply` would silently re-enable.
set -euo pipefail

CMD="${1:-}"
PROFILE="${AVNI_AWS_PROFILE:-avni-load-test}"
REGION="${AVNI_AWS_REGION:-ap-south-1}"
ENVIRONMENT="${AVNI_ENVIRONMENT:-loadtest}"
DB_INSTANCE="${AVNI_DB_INSTANCE:-avni-loadtest}"
HOLD_PARAM="${AVNI_HOLD_PARAM:-/avni/${ENVIRONMENT}/teardown-hold}"
EXPECT_ACCOUNT=936573213727
PROD_ACCOUNT=118388513628
TOFU_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../tofu/envs/loadtest" && pwd)"

# Credentials come from one of two places and the flag matters. If
# aws-session.sh (or CI, or OIDC) has already exported credentials, passing
# --profile OVERRIDES them and sends the CLI back down the assume-role path
# that needs an MFA code it cannot ask for. So only name the profile when
# nothing is already in the environment.
if [ -n "${AWS_ACCESS_KEY_ID:-}" ]; then
  aws_() { aws "$@" --region "$REGION"; }
  CRED_SOURCE="environment"
else
  aws_() { aws "$@" --profile "$PROFILE" --region "$REGION"; }
  CRED_SOURCE="profile $PROFILE"
fi

# start/stop-db-instance fails for two very different reasons and the difference
# matters. InvalidDBInstanceState means the instance is already in, or heading
# for, the state we asked for — benign. EVERYTHING ELSE is a real failure, and
# InsufficientDBInstanceCapacity is the one that bites: AWS has no room for the
# instance class in the instance's AZ, so the call is rejected outright.
#
# This used to be `2>/dev/null || echo "already starting or running"`, which
# reported exactly that for a capacity rejection. On 2026-09-30 `start` printed
# a reassuring message, exited 0, and left the database stopped — the 502 that
# followed looked like an application fault. Discarding stderr on a call that
# can legitimately fail is how a cost-control script lies to you.
rds_status() {
  aws_ rds describe-db-instances --db-instance-identifier "$DB_INSTANCE" \
    --query 'DBInstances[0].DBInstanceStatus' --output text 2>/dev/null || echo absent
}

# Sets RDS_ERR to the raw AWS error when it returns non-zero, so the caller can
# offer advice specific to the failure instead of guessing.
RDS_ERR=""

# How long to keep retrying a capacity rejection, and how long to wait between
# attempts. Overridable so a scheduled caller can be more patient than a person.
# 1800, not 600: on 2026-10-08 six attempts over ten minutes gave up, and a
# thirty-minute window then succeeded on its second attempt. See RESIZE.md.
RDS_RETRY_SECONDS="${AVNI_RDS_RETRY_SECONDS:-1800}"
RDS_RETRY_INTERVAL="${AVNI_RDS_RETRY_INTERVAL:-120}"
EC2_RETRY_SECONDS="${AVNI_EC2_RETRY_SECONDS:-600}"
EC2_RETRY_INTERVAL="${AVNI_EC2_RETRY_INTERVAL:-60}"
rds_transition() {
  local verb="$1" gerund="$2" out rc now
  set +e
  out=$(aws_ rds "${verb}-db-instance" --db-instance-identifier "$DB_INSTANCE" \
          --query 'DBInstance.DBInstanceStatus' --output text 2>&1)
  rc=$?
  set -e
  RDS_ERR=""

  if [ "$rc" -eq 0 ]; then
    echo "rds: $gerund $DB_INSTANCE (status: $out)"
    return 0
  fi

  # Ask what state the instance is actually in rather than parsing the message.
  # "already stopped" and "cannot stop, it has a read replica" are BOTH
  # InvalidDBInstanceState, so treating that code as benign would swallow the
  # replica case — exactly the failure this function exists to surface. Only the
  # status distinguishes them.
  now=$(rds_status)
  case "$verb:$now" in
    start:available|start:starting|start:backing-up|start:modifying)
      echo "rds: $DB_INSTANCE is already $now, nothing to do"; return 0 ;;
    stop:stopped|stop:stopping)
      echo "rds: $DB_INSTANCE is already $now, nothing to do"; return 0 ;;
  esac

  RDS_ERR=$(printf '%s\n' "$out" | sed '/^[[:space:]]*$/d')
  {
    echo "rds: FAILED to $verb $DB_INSTANCE (current status: $now)"
    printf '%s\n' "$RDS_ERR" | sed 's/^/      /'
  } >&2
  return 1
}

# RETRY, BUT ONLY FOR CAPACITY.
#
#   InsufficientDBInstanceCapacity means AWS had no room for this class in the
#   instance's AZ AT THAT MOMENT. Observed on 30 Sep and 1 Oct 2026: rejected on
#   the first attempt, accepted ~120s later, both times. So it is not a shortage
#   to work around, it is a race to re-enter.
#
#   A person can retry by hand; a schedule cannot. #109 task 4.4 wants an
#   unattended stop, which implies an unattended start, and a single-shot start
#   would simply fail on a morning like those two. Hence a bounded retry here
#   rather than in a caller.
#
# EVERYTHING ELSE FAILS IMMEDIATELY. Retrying DBInstanceNotFound, or a stop
# blocked by a read replica, would turn a clear error into a ten-minute silence
# and then the same error -- which is the failure mode the error handling in this
# file exists to prevent. The distinction is RDS_ERR, set above.
rds_transition_retrying() {
  local verb="$1" gerund="$2" deadline attempt=1
  deadline=$(( $(date +%s) + RDS_RETRY_SECONDS ))

  while :; do
    if rds_transition "$verb" "$gerund"; then return 0; fi

    printf '%s' "$RDS_ERR" | grep -q 'InsufficientDBInstanceCapacity' || return 1

    if [ "$(date +%s)" -ge "$deadline" ]; then
      {
        echo "rds: gave up after ${attempt} attempts over ~${RDS_RETRY_SECONDS}s."
        echo "      The AZ has not freed up a $(aws_ rds describe-db-instances \
                --db-instance-identifier "$DB_INSTANCE" \
                --query 'DBInstances[0].DBInstanceClass' --output text 2>/dev/null) slot."
        echo "      This instance is pinned to one AZ only by where it was created, and the"
        echo "      subnet group already spans three. Restoring the latest snapshot into"
        echo "      another AZ is the durable fix -- and the only way to change the class of"
        echo "      a stopped instance. See issue #109 task 4.3."
      } >&2
      return 1
    fi

    echo "rds: no capacity in the AZ (attempt ${attempt}); retrying in ${RDS_RETRY_INTERVAL}s" >&2
    attempt=$(( attempt + 1 ))
    sleep "$RDS_RETRY_INTERVAL"
  done
}

# **EC2 runs out of capacity in the same AZ, for the same reason, and had no
# retry.** On 7 Oct 2026 ap-south-1a refused db.m6g.large four times and then
# m6g.large and m6g.xlarge as well. RDS recovered because of the retry above;
# the EC2 call was a bare invocation under `set -e`, so the script died there --
# the warm-up never ran, and because callers pipe this through `tail` the
# pipeline returned tail's zero. A start that did not start anything reported
# success.
#
# Classified by ACTUAL STATE, not by the error alone, for the same reason
# rds_transition is: StartInstances is not atomic across instances, so a partial
# failure can leave some running. Anything already running or pending needs no
# retry, and only the remainder is worth asking about again.
ec2_pending_ids() {
  # Instances that still need starting. Deliberately not 'stopping' -- an
  # instance mid-stop cannot be started and asking only earns an error.
  # With AVNI_START_APPS=no the app hosts are left out: see `start`.
  local q='Reservations[].Instances[].InstanceId'
  [ "$START_APPS" = "no" ] && q="Reservations[].Instances[?!(Tags[?Key=='Role' && Value=='avni-server'])].InstanceId"
  aws_ ec2 describe-instances \
    --filters "Name=tag:Environment,Values=${ENVIRONMENT}" \
              "Name=instance-state-name,Values=stopped" \
    --query "$q" --output text
}

ec2_start_retrying() {
  local deadline attempt=1 todo
  deadline=$(( $(date +%s) + EC2_RETRY_SECONDS ))

  while :; do
    todo=$(ec2_pending_ids)
    [ -n "$todo" ] || { echo "ec2: all instances already running or pending"; return 0; }

    # shellcheck disable=SC2086
    if EC2_ERR=$(aws_ ec2 start-instances --instance-ids $todo \
                   --query 'StartingInstances[].{id:InstanceId,state:CurrentState.Name}' \
                   --output table 2>&1); then
      printf '%s\n' "$EC2_ERR"
      return 0
    fi

    printf '%s' "$EC2_ERR" | grep -q 'InsufficientInstanceCapacity' || {
      printf '%s\n' "$EC2_ERR" >&2
      return 1
    }

    if [ "$(date +%s)" -ge "$deadline" ]; then
      {
        echo "ec2: gave up after ${attempt} attempts over ~${EC2_RETRY_SECONDS}s."
        echo "      The AZ has no room for these instance types. Still stopped:"
        ec2_pending_ids | tr '\t' '\n' | sed 's/^/        /'
        echo "      Unlike RDS these are not pinned -- the launch template spans the"
        echo "      subnets, so a stopped instance can be replaced in another AZ by"
        echo "      tainting it in OpenTofu. Cheaper first: wait, or start them one at a"
        echo "      time, since capacity is per instance type."
      } >&2
      return 1
    fi

    echo "ec2: no capacity in the AZ (attempt ${attempt}); retrying in ${EC2_RETRY_INTERVAL}s" >&2
    attempt=$(( attempt + 1 ))
    sleep "$EC2_RETRY_INTERVAL"
  done
}

usage() {
  cat >&2 <<USAGE
usage: $(basename "$0") {status|stop|start|start-apps|stop-apps|stop-idle|destroy|hold|release}

  status      what is running, what it is costing, and any hold
  stop        stop EC2 and RDS now, regardless of any hold
  start       bring them back (AVNI_START_APPS=no: all but the app hosts, no warm-up)
  start-apps  start the app hosts one at a time, wait for /ping and target health
  stop-apps   stop only the app hosts
  stop-idle   stop UNLESS an unexpired hold exists — this is what a scheduler calls
  destroy     tofu destroy, after proving the baseline snapshot survives it
  hold [h] [reason]
              suppress stop-idle for h hours (default 16, enough for a 12-hour
              soak plus slack). Reason is recorded and shown by status
  release     clear the hold

  Environment: AVNI_AWS_PROFILE AVNI_AWS_REGION AVNI_ENVIRONMENT AVNI_DB_INSTANCE
               AVNI_START_APPS=no  AVNI_WARMUP=no
USAGE
  exit 2
}

# ------------------------------------------------------------------ guards
# Same shape as bootstrap-state-backend.sh. This script stops and destroys
# things; running it against the wrong account is the worst outcome in the repo.
# **"starting" is not "available", and "available" is not "accepting connections".**
# On 23 Oct 2026 `start` issued the RDS start, started the instances, and handed
# over to the warm-up as soon as /ping answered -- which it does without a
# database. The app had booted before RDS could take a connection, every request
# in the warm-up's first minute died with "Connection refused" inside the
# authentication filter, and the warm-up reported "Not warmed" on an environment
# that was fine ninety seconds later. The pool recovers on its own; the warm-up
# does not. So `start` now waits twice: for RDS to report available, and then
# for the database to actually accept a TCP connection, probed from the app host
# because that is the host whose route and security group matter. Only then is
# the warm-up worth running.
RDS_AVAILABLE_SECONDS="${AVNI_RDS_AVAILABLE_SECONDS:-900}"
# **AVNI_START_APPS=no starts the database and every host except the app hosts.**
# For a dataset reload, which runs its psql sessions on the injector: the app
# copies would only idle through it. `start-apps` brings them up afterwards.
START_APPS="${AVNI_START_APPS:-yes}"
# **AVNI_WARMUP=no skips env-warmup.sh after `start`.** The warm-up drives the
# load-test injector against loadtest.avniproject.org; another environment
# (vapt) has neither, and would only see it fail.
WARMUP="${AVNI_WARMUP:-yes}"
APP_PING_SECONDS="${AVNI_APP_PING_SECONDS:-600}"
DB_ACCEPT_SECONDS="${AVNI_DB_ACCEPT_SECONDS:-600}"

rds_wait_available() {
  local deadline status t0
  t0=$(date +%s); deadline=$(( t0 + RDS_AVAILABLE_SECONDS ))
  while :; do
    status=$(rds_status)
    case "$status" in
      available) echo "rds: available after $(( $(date +%s) - t0 ))s"; return 0 ;;
      stopped|absent|failed|deleting)
        echo "rds: $DB_INSTANCE is $status; it will not become available" >&2; return 1 ;;
    esac
    if [ "$(date +%s)" -ge "$deadline" ]; then
      echo "rds: still $status after ${RDS_AVAILABLE_SECONDS}s; giving up" >&2; return 1
    fi
    echo "rds: $status, waiting ..."
    sleep 30
  done
}

app_instance_id() {
  aws_ ec2 describe-instances \
    --filters "Name=tag:Environment,Values=${ENVIRONMENT}" "Name=tag:Role,Values=avni-server" \
              "Name=instance-state-name,Values=running,pending" \
    --query 'Reservations[0].Instances[0].InstanceId' --output text 2>/dev/null
}

role_instance_id() {
  aws_ ec2 describe-instances \
    --filters "Name=tag:Environment,Values=${ENVIRONMENT}" "Name=tag:Role,Values=$1" \
              "Name=instance-state-name,Values=running,pending" \
    --query 'Reservations[0].Instances[0].InstanceId' --output text 2>/dev/null
}

# App hosts in start order: the original first, then avni-server-2..N.
app_ids_ordered() {
  aws_ ec2 describe-instances \
    --filters "Name=tag:Environment,Values=${ENVIRONMENT}" "Name=tag:Role,Values=avni-server" \
              "Name=instance-state-name,Values=running,stopped,stopping,pending" \
    --query 'Reservations[].Instances[].[Tags[?Key==`Name`]|[0].Value,InstanceId]' --output text \
    | sort -V | awk '{print $2}'
}

ssh_host() {  # <instance id> <command>
  local id="$1"; shift
  local proxy="${AVNI_EICE_PROXY:-$(dirname "${BASH_SOURCE[0]}")/../../configure/scripts/eice-ssh-proxy.sh}"
  ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
      -o ConnectTimeout=20 -o ProxyCommand="$proxy %h" "ubuntu@$id" "$@" 2>/dev/null
}

db_wait_accepting() {
  local host app proxy deadline t0
  host=$(aws_ rds describe-db-instances --db-instance-identifier "$DB_INSTANCE" \
           --query 'DBInstances[0].Endpoint.Address' --output text 2>/dev/null)
  # From the injector when the app hosts were left stopped; it reaches 5432 too.
  if [ "$START_APPS" = "no" ]; then app=$(role_instance_id injector); else app=$(app_instance_id); fi
  if [ -z "$host" ] || [ "$host" = "None" ] || [ -z "$app" ] || [ "$app" = "None" ]; then
    echo "db: cannot probe (endpoint '${host:-?}', app instance '${app:-?}'); not waiting" >&2
    return 1
  fi
  proxy="${AVNI_EICE_PROXY:-$(dirname "${BASH_SOURCE[0]}")/../../configure/scripts/eice-ssh-proxy.sh}"
  t0=$(date +%s); deadline=$(( t0 + DB_ACCEPT_SECONDS ))
  # A TCP accept on 5432 is enough: RDS opens the port only once Postgres is up,
  # and "refused" is exactly the failure this guards against. bash's /dev/tcp
  # needs nothing installed on the host.
  while :; do
    if ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
           -o ConnectTimeout=20 -o ProxyCommand="$proxy %h" "ubuntu@$app" \
           "timeout 5 bash -c 'exec 3<>/dev/tcp/$host/5432' 2>/dev/null" 2>/dev/null; then
      echo "db: $host accepts connections after $(( $(date +%s) - t0 ))s (probed from $app)"
      return 0
    fi
    if [ "$(date +%s)" -ge "$deadline" ]; then
      echo "db: $host not accepting connections after ${DB_ACCEPT_SECONDS}s; giving up" >&2
      return 1
    fi
    echo "db: not accepting yet, waiting ..."
    sleep 15
  done
}

assert_account() {
  local account
  account=$(aws_ sts get-caller-identity --query Account --output text)
  if [ "$account" = "$PROD_ACCOUNT" ]; then
    echo "REFUSING: profile $PROFILE resolves to PRODUCTION ($PROD_ACCOUNT)." >&2
    exit 1
  fi
  if [ "$account" != "$EXPECT_ACCOUNT" ]; then
    echo "REFUSING: account $account is not the load-test account ($EXPECT_ACCOUNT)." >&2
    exit 1
  fi
}

instance_ids() {
  aws_ ec2 describe-instances \
    --filters "Name=tag:Environment,Values=${ENVIRONMENT}" \
              "Name=instance-state-name,Values=running,stopped,stopping,pending" \
    --query 'Reservations[].Instances[].InstanceId' --output text
}

# Returns 0 when a hold is active and unexpired.
hold_active() {
  local raw expires
  raw=$(aws_ ssm get-parameter --name "$HOLD_PARAM" --query Parameter.Value --output text 2>/dev/null) || return 1
  expires=${raw%%|*}
  [ -n "$expires" ] || return 1
  # Integer epoch comparison; no date parsing, so no GNU/BSD date divergence.
  [ "$(date -u +%s)" -lt "$expires" ]
}

hold_describe() {
  local raw expires reason now
  raw=$(aws_ ssm get-parameter --name "$HOLD_PARAM" --query Parameter.Value --output text 2>/dev/null) || {
    echo "hold:    none"; return 0; }
  expires=${raw%%|*}; reason=${raw#*|}; now=$(date -u +%s)
  if [ "$now" -lt "$expires" ]; then
    printf 'hold:    ACTIVE for %d more hours — %s\n' $(( (expires - now) / 3600 )) "$reason"
  else
    printf 'hold:    lapsed %d hours ago (ignored) — %s\n' $(( (now - expires) / 3600 )) "$reason"
  fi
}

case "$CMD" in
  status)
    assert_account
    echo "account: $EXPECT_ACCOUNT  environment: $ENVIRONMENT  credentials: $CRED_SOURCE"
    hold_describe
    echo
    aws_ ec2 describe-instances \
      --filters "Name=tag:Environment,Values=${ENVIRONMENT}" \
      --query 'Reservations[].Instances[].{role:Tags[?Key==`Role`]|[0].Value,type:InstanceType,state:State.Name,id:InstanceId}' \
      --output table
    aws_ rds describe-db-instances --db-instance-identifier "$DB_INSTANCE" \
      --query 'DBInstances[0].{class:DBInstanceClass,status:DBInstanceStatus,storage:AllocatedStorage,multiaz:MultiAZ}' \
      --output table 2>/dev/null || echo "rds: $DB_INSTANCE not present (destroyed?)"

    # The seven-day trap, counted rather than remembered. RDS reports no
    # stop time, so the most recent stop event in the event log is the source.
    if [ "$(aws_ rds describe-db-instances --db-instance-identifier "$DB_INSTANCE" \
              --query 'DBInstances[0].DBInstanceStatus' --output text 2>/dev/null)" = "stopped" ]; then
      echo
      echo "RDS is STOPPED. AWS restarts a stopped instance after 7 days, billing as running."
      # The rule db-autostop.tf creates (enable_db_autostop) answers that restart.
      if [ "$(aws_ events describe-rule --name "avni-${ENVIRONMENT}-db-autostop" \
                --query State --output text 2>/dev/null)" = "ENABLED" ]; then
        echo "Auto-stop is on (avni-${ENVIRONMENT}-db-autostop): that restart is stopped again."
      elif [ "$ENVIRONMENT" = "loadtest" ]; then
        echo "For a gap longer than that: db-baseline.sh capture, then '$(basename "$0") destroy'."
      else
        echo "No auto-stop for $ENVIRONMENT: start or stop it again within the week."
      fi
    fi
    ;;

  stop|stop-idle)
    assert_account
    if [ "$CMD" = "stop-idle" ] && hold_active; then
      hold_describe
      echo "stop-idle: hold active, leaving the environment running"
      exit 0
    fi

    IDS=$(instance_ids)
    if [ -n "$IDS" ]; then
      # shellcheck disable=SC2086
      aws_ ec2 stop-instances --instance-ids $IDS --query 'StoppingInstances[].{id:InstanceId,state:CurrentState.Name}' --output table
    else
      echo "no instances tagged Environment=$ENVIRONMENT"
    fi

    # A read replica blocks stopping the primary. Say so plainly rather than
    # letting the API error stand on its own.
    RDS_RC=0
    rds_transition_retrying stop stopping || RDS_RC=1
    if [ "$RDS_RC" -ne 0 ] && printf '%s' "$RDS_ERR" | grep -q 'InvalidDBInstanceState'; then
      echo "      RDS forbids stopping a primary that has a read replica. If one exists," >&2
      echo "      destroy it first. 'status' shows replicas." >&2
    fi
    echo
    echo "Storage still bills (~USD 90/month). Beyond a week, destroy instead."
    # EC2 is stopped by now either way; a non-zero exit says the DB is still
    # billing as running, which is the whole point of having stopped.
    exit "$RDS_RC"
    ;;

  start)
    assert_account
    IDS=$(instance_ids)
    # RDS first: it takes minutes and the app is useless without it, so
    # starting it first overlaps the waits rather than serialising them.
    RDS_RC=0
    rds_transition_retrying start starting || RDS_RC=1
    if [ "$RDS_RC" -ne 0 ] && printf '%s' "$RDS_ERR" | grep -q 'InsufficientDBInstanceCapacity'; then
      echo "      AWS has no room for this instance class in the AZ the instance is" >&2
      echo "      pinned to. Usually transient — retry. If it persists, restore the" >&2
      echo "      latest snapshot into another AZ or a smaller class; a stopped" >&2
      echo "      instance cannot have its class changed in place." >&2
    fi
    EC2_RC=0
    if [ -n "$IDS" ]; then
      ec2_start_retrying || EC2_RC=1
    fi
    echo
    echo "Instance IDs are unchanged by stop/start, so the Ansible dynamic"
    echo "inventory still resolves. Public IPs are NOT: the injector keeps its"
    echo "elastic IP, but re-check anything else you enrolled."
    # A warm-up, unless RDS failed to start -- warming against a database that
    # never came up measures nothing and would bury the real error in Gatling
    # output. A just-restarted server delivers about a third of its warm
    # throughput (avni-perf docs/findings-case1.md), and on 5 Oct the only
    # reason the morning sweep looked sane was that its first run happened to be
    # gentle enough to act as one. env-warmup.sh never fails the start.
    #
    # And not until the database accepts connections: see rds_wait_available.
    DB_RC=0
    if [ "$RDS_RC" -eq 0 ] && [ "$EC2_RC" -eq 0 ]; then
      echo
      rds_wait_available && db_wait_accepting || DB_RC=1
    fi
    if [ "$START_APPS" = "no" ]; then
      echo
      echo "App hosts left stopped (AVNI_START_APPS=no): no warm-up. Bring them up"
      echo "with '$(basename "$0") start-apps' and warm up before measuring."
    elif [ "$WARMUP" = "no" ]; then
      [ "$DB_RC" -eq 0 ] && echo "Database accepting connections; warm-up skipped (AVNI_WARMUP=no)."
    elif [ "$RDS_RC" -eq 0 ] && [ "$EC2_RC" -eq 0 ] && [ "$DB_RC" -eq 0 ]; then
      echo
      "$(dirname "${BASH_SOURCE[0]}")/env-warmup.sh" || true
    elif [ "$RDS_RC" -ne 0 ]; then
      echo "Skipping warm-up: the database did not start." >&2
    elif [ "$EC2_RC" -ne 0 ]; then
      echo "Skipping warm-up: the instances did not start." >&2
    else
      echo "Skipping warm-up: the database is not accepting connections. The app" >&2
      echo "server's pool recovers on its own once it does; re-run start for the" >&2
      echo "warm-up, or warm up by hand with env-warmup.sh." >&2
    fi
    # The app server comes up regardless and will serve 502 against a database
    # that never started, so a non-zero exit here is the only honest signal --
    # and the same holds for instances that never started at all. Callers that
    # pipe this through `tail` get the pipeline's status, not this one, which is
    # how 7 Oct's failed start reported success: use PIPESTATUS or do not pipe.
    [ "$RDS_RC" -eq 0 ] && [ "$EC2_RC" -eq 0 ] && [ "$DB_RC" -eq 0 ] || exit 1
    exit 0
    ;;

  destroy)
    assert_account
    # tofu reads credentials from the environment, not from --profile, and its
    # KMS key provider cannot prompt for MFA. Fail here with the fix rather
    # than several minutes in with an opaque encryption error.
    if [ -z "${AWS_ACCESS_KEY_ID:-}" ]; then
      echo "destroy needs credentials in the environment, not just a profile:" >&2
      echo "  . $(dirname "${BASH_SOURCE[0]}")/aws-session.sh" >&2
      exit 1
    fi
    # Refuse unless the dataset is safe. A destroy without a baseline is days
    # of generation thrown away, and it is not recoverable afterwards.
    echo "Verifying the baseline snapshot survives a destroy..."
    "$(dirname "${BASH_SOURCE[0]}")/db-baseline.sh" verify || {
      echo >&2
      echo "REFUSING: no verified baseline snapshot." >&2
      echo "Run 'db-baseline.sh capture' first, or set AVNI_ALLOW_DATALOSS=1 if the" >&2
      echo "dataset genuinely does not matter yet." >&2
      [ "${AVNI_ALLOW_DATALOSS:-}" = "1" ] || exit 1
      echo "AVNI_ALLOW_DATALOSS=1 — continuing without a baseline." >&2
    }
    echo
    echo "Destroying $ENVIRONMENT. The state bucket, the KMS key and the baseline"
    echo "snapshot are outside this root and survive."
    tofu -chdir="$TOFU_DIR" destroy
    ;;

  start-apps)
    # **One copy at a time**, each serving /ping before the next starts: every
    # start runs Flyway against the shared database, as loadtest_avni_servers.yml's
    # serial: 1 does for a configure. Then every copy a healthy target. No warm-up:
    # the caller warms up immediately before it measures.
    assert_account
    for id in $(app_ids_ordered); do
      state=$(aws_ ec2 describe-instances --instance-ids "$id" --query 'Reservations[0].Instances[0].State.Name' --output text)
      [ "$state" = "stopping" ] && { aws_ ec2 wait instance-stopped --instance-ids "$id"; state=stopped; }
      if [ "$state" = "stopped" ]; then
        attempt=1
        until aws_ ec2 start-instances --instance-ids "$id" >/dev/null 2>/tmp/.start-apps.err.$$; do
          grep -q InsufficientInstanceCapacity /tmp/.start-apps.err.$$ && [ $attempt -lt 10 ] \
            || { cat /tmp/.start-apps.err.$$ >&2; rm -f /tmp/.start-apps.err.$$; exit 1; }
          echo "app $id: no capacity in the AZ (attempt $attempt); retrying in ${EC2_RETRY_INTERVAL:-60}s" >&2
          attempt=$(( attempt + 1 )); sleep "${EC2_RETRY_INTERVAL:-60}"
        done
        rm -f /tmp/.start-apps.err.$$
      fi
      aws_ ec2 wait instance-running --instance-ids "$id"
      t0=$(date +%s)
      until [ "$(ssh_host "$id" 'curl -s -o /dev/null -w "%{http_code}" --max-time 5 http://localhost:8021/ping')" = "200" ]; do
        [ $(( $(date +%s) - t0 )) -ge "$APP_PING_SECONDS" ] && { echo "app $id: no /ping 200 after ${APP_PING_SECONDS}s" >&2; exit 1; }
        sleep 10
      done
      echo "app $id: serving after $(( $(date +%s) - t0 ))s"
    done
    TG=$(aws_ elbv2 describe-target-groups --names "avni-${ENVIRONMENT}-app" --query 'TargetGroups[0].TargetGroupArn' --output text)
    want=$(app_ids_ordered | wc -l | tr -d ' '); t0=$(date +%s)
    until [ "$(aws_ elbv2 describe-target-health --target-group-arn "$TG" \
                 --query 'TargetHealthDescriptions[?TargetHealth.State==`healthy`].Target.Id' --output text | wc -w | tr -d ' ')" = "$want" ]; do
      [ $(( $(date +%s) - t0 )) -ge 300 ] && { echo "not every app host is a healthy target after 300s:" >&2
        aws_ elbv2 describe-target-health --target-group-arn "$TG" --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' --output text >&2; exit 1; }
      sleep 10
    done
    echo "all $want app hosts healthy behind the load balancer. Warm up before measuring."
    ;;

  stop-apps)
    # Only the app hosts, e.g. between runs while the injector reloads a dataset.
    assert_account
    IDS=$(app_ids_ordered | tr '\n' ' ')
    [ -n "${IDS// /}" ] || { echo "no app hosts"; exit 0; }
    # shellcheck disable=SC2086
    aws_ ec2 stop-instances --instance-ids $IDS \
      --query 'StoppingInstances[].{id:InstanceId,state:CurrentState.Name}' --output table
    # shellcheck disable=SC2086
    aws_ ec2 wait instance-stopped --instance-ids $IDS && echo "app hosts stopped: $IDS"
    ;;

  hold)
    assert_account
    HOURS="${2:-16}"
    REASON="${3:-unspecified}"
    EXPIRES=$(( $(date -u +%s) + HOURS * 3600 ))
    aws_ ssm put-parameter --name "$HOLD_PARAM" --type String --overwrite \
      --value "${EXPIRES}|${REASON}" >/dev/null
    printf 'hold set for %s hours (%s)\n' "$HOURS" "$REASON"
    echo "stop-idle will skip until then, and ignore it afterwards without being told."
    ;;

  release)
    assert_account
    aws_ ssm delete-parameter --name "$HOLD_PARAM" 2>/dev/null && echo "hold cleared" || echo "no hold to clear"
    ;;

  *) usage ;;
esac
