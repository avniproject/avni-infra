#!/usr/bin/env bash
# Delete exported data files from a media bucket 90 days after they are created.
# https://github.com/avniproject/avni-infra/issues/128
#
#   media-bucket-lifecycle.sh staging|prerelease|prod|prod-dr            show the change
#   media-bucket-lifecycle.sh staging|prerelease|prod|prod-dr --apply    make the change
#   media-bucket-lifecycle.sh staging --test [--apply]                   add only a 1-day rule on
#                                                                        lifecycle-test/, to try it out
#
# This script is the record of the rule: run it again on a rebuilt bucket.
#
# TWO PARTS TO THE RULE. The buckets are versioned, so Expiration alone only hides a file behind
# a delete marker. NoncurrentVersionExpiration is what removes the data, one day later.
#
# PROD-DR NEEDS ITS OWN RUN. prod-user-media is copied to Hyderabad, and deletes are deliberately
# not passed on, so without the rule there every export would live on in the copy.
#
# S3 REPLACES THE WHOLE LIFECYCLE CONFIGURATION ON WRITE. The script keeps every rule it does not
# own. A run without --test removes the test rule.
#
# Profile: avni-readonly to show, avni-admin to apply. Override with AVNI_AWS_PROFILE.
set -euo pipefail

ACCOUNT=118388513628
usage() { sed -n '4,8p' "$0" | sed 's/^# *//' >&2; exit 2; }

[ $# -ge 1 ] || usage
TARGET=$1; shift
APPLY=false; TEST=false
for arg in "$@"; do
  case "$arg" in
    --apply) APPLY=true ;;
    --test)  TEST=true ;;
    *) usage ;;
  esac
done

REGION=ap-south-1
case "$TARGET" in
  staging|prerelease|prod) BUCKET="$TARGET-user-media" ;;
  prod-dr) BUCKET=prod-user-media-dr-hyderabad; REGION=ap-south-2 ;;
  *) usage ;;
esac
if $TEST && [ "$TARGET" != staging ]; then echo "REFUSING: --test is for staging only." >&2; exit 1; fi

if $APPLY; then PROFILE="${AVNI_AWS_PROFILE:-avni-admin}"; else PROFILE="${AVNI_AWS_PROFILE:-avni-readonly}"; fi
s3api() { local op=$1; shift; aws s3api "$op" --bucket "$BUCKET" --expected-bucket-owner "$ACCOUNT" --profile "$PROFILE" --region "$REGION" "$@"; }

# "No configuration" is an empty one. Any other failure must stop here: treating it as empty
# would wipe the rules already on the bucket.
read_config() {
  local out
  if out=$(s3api get-bucket-lifecycle-configuration --output json 2>&1); then
    printf '%s\n' "$out"
  elif [[ "$out" == *"(NoSuchLifecycleConfiguration)"* ]]; then
    echo '{"Rules":[]}'
  else
    echo "Could not read the lifecycle rules on $BUCKET: $out" >&2
    return 1
  fi
}
normalise() { jq -S '.Rules |= sort_by(.ID)'; }

CURRENT=$(read_config)
WANTED=$(printf '%s' "$CURRENT" | jq --argjson test "$TEST" '
  def rule($id; $prefix; $days): {
    ID: $id, Status: "Enabled", Filter: {Prefix: $prefix},
    Expiration: {Days: $days}, NoncurrentVersionExpiration: {NoncurrentDays: 1}};
  if $test
  then .Rules |= (map(select(.ID != "test-expire")) + [rule("test-expire"; "lifecycle-test/"; 1)])
  else .Rules |= (map(select(.ID != "expire-exports" and .ID != "test-expire")) + [rule("expire-exports"; "exports/"; 90)])
  end')

echo "bucket: $BUCKET ($REGION)"
if diff -u -L current -L wanted <(printf '%s' "$CURRENT" | normalise) <(printf '%s' "$WANTED" | normalise); then
  echo "Already in place. Nothing to change."
  exit 0
fi
if ! $APPLY; then echo "Nothing changed. Run again with --apply to make this change."; exit 0; fi

# This setting sits beside the rules, and S3 resets it to its default when it is left out.
SIZE=$(printf '%s' "$CURRENT" | jq -r '.TransitionDefaultMinimumObjectSize // "all_storage_classes_128K"')
s3api put-bucket-lifecycle-configuration --transition-default-minimum-object-size "$SIZE" \
  --lifecycle-configuration "$(printf '%s' "$WANTED" | jq -c '{Rules}')" >/dev/null

# S3 can take a few seconds to return the new rules.
for _ in 1 2 3 4 5 6; do
  LIVE=$(read_config)
  if [ "$(printf '%s' "$LIVE" | normalise | jq -c .Rules)" = "$(printf '%s' "$WANTED" | normalise | jq -c .Rules)" ]; then
    echo "Applied, and read back from S3."
    exit 0
  fi
  sleep "${RETRY_SECONDS:-5}"
done
echo "S3 accepted the change but does not return the expected rules yet. Run again without --apply to check." >&2
exit 1
