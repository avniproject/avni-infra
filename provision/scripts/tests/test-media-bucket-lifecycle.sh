#!/usr/bin/env bash
# Offline test for media-bucket-lifecycle.sh. A fake `aws` keeps the bucket's rules in a file.
set -uo pipefail
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/media-bucket-lifecycle.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export STATE="$TMP/state.json" CALLS="$TMP/calls" RETRY_SECONDS=0
export PATH="$TMP:$PATH"
cat > "$TMP/aws" <<'F'
#!/usr/bin/env bash
echo "$*" >> "$CALLS"
[ -z "${FAIL:-}" ] || { echo "An error occurred (AccessDenied) when calling" >&2; exit 254; }
case "$2" in
  get-*) [ -f "$STATE" ] && cat "$STATE" || { echo "An error occurred (NoSuchLifecycleConfiguration) when calling" >&2; exit 254; } ;;
  put-*) [ -z "${DROP:-}" ] || exit 0
         while [ $# -gt 0 ]; do
           case "$1" in --lifecycle-configuration) c=$2 ;; --transition-default-minimum-object-size) s=$2 ;; esac; shift
         done
         jq --arg s "$s" '. + {TransitionDefaultMinimumObjectSize: $s}' <<<"$c" > "$STATE" ;;
esac
F
chmod +x "$TMP/aws"
fails=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
reset() { rm -f "$STATE"; : > "$CALLS"; }
run() { OUT=$("$SCRIPT" "$@" 2>&1); RC=$?; }
q() { jq -e "$1" "$STATE" >/dev/null; }

reset; run staging
ok "without --apply nothing is written" '[ $RC = 0 ] && ! grep -q put- "$CALLS" && grep -q avni-readonly "$CALLS"'

reset; run staging --apply
ok "empty bucket gets the rule" '[ $RC = 0 ] && q ".Rules == [{ID:\"expire-exports\",Status:\"Enabled\",Filter:{Prefix:\"exports/\"},Expiration:{Days:90},NoncurrentVersionExpiration:{NoncurrentDays:1}}]"'
: > "$CALLS"; run staging --apply
ok "second run writes nothing" '[ $RC = 0 ] && ! grep -q put- "$CALLS"'

reset; echo '{"TransitionDefaultMinimumObjectSize":"varies_by_storage_class","Rules":[{"ID":"AbortIncompleteMultipartUploads","Filter":{"Prefix":""},"Status":"Enabled","AbortIncompleteMultipartUpload":{"DaysAfterInitiation":7}}]}' > "$STATE"
run prod --apply
ok "an existing rule and size setting are kept" '[ $RC = 0 ] && q "(.Rules|length)==2 and .Rules[0].AbortIncompleteMultipartUpload.DaysAfterInitiation==7 and .TransitionDefaultMinimumObjectSize==\"varies_by_storage_class\""'

reset; run staging --test --apply
ok "--test adds only the 1-day rule" '[ $RC = 0 ] && q "(.Rules|length)==1 and .Rules[0].Filter.Prefix==\"lifecycle-test/\" and .Rules[0].Expiration.Days==1"'
run staging --apply
ok "a normal run removes the test rule" '[ $RC = 0 ] && q "[.Rules[].ID]==[\"expire-exports\"]"'

reset; run prod --test --apply
ok "--test is refused outside staging" '[ $RC = 1 ] && [ ! -s "$CALLS" ]'
reset; FAIL=1 run prod --apply
ok "a failed read stops before any write" '[ $RC != 0 ] && ! grep -q put- "$CALLS"'
reset; DROP=1 run staging --apply
ok "a write that does not show up is reported" '[ $RC = 1 ]'
reset; run prod-dr --apply
ok "prod-dr uses the Hyderabad bucket and region" 'grep -q "prod-user-media-dr-hyderabad.*ap-south-2" "$CALLS"'
reset; run production --apply
ok "an unknown target is refused" '[ $RC = 2 ] && [ ! -s "$CALLS" ]'
[ $fails = 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
