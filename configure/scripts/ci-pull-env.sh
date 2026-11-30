#!/usr/bin/env bash
# For a CircleCI deploy job: print the export lines that make avni-infra's roles download the build on the
# server instead of pushing it (task 74 follow-up). Use:
#   eval "$(~/avni-infra/configure/scripts/ci-pull-env.sh <repo> <build-job> <artifact-name> <local-file> <PREFIX>)"
# PREFIX is APPLICATION_ZIP or WEBAPP_ZIP. It prints <PREFIX>_URL and <PREFIX>_SHA256, the sha256 of the
# workspace copy this job already holds, so the server accepts only those exact bytes.
# It never fails the job: when it cannot find the link it says why on stderr and prints nothing, and the
# deploy falls back to pushing the build. Public projects need no CircleCI token.
set -u
repo=$1 job=$2 name=$3 file=$4 prefix=$5
api=https://circleci.com/api/v2
why() { echo "ci-pull-env: $* — falling back to pushing the build" >&2; exit 0; }
[ -f "$file" ] || why "local build $file not found"
command -v jq >/dev/null 2>&1 || why "jq not installed"
num=""
# The build job writes its own number into the workspace: build_job_number (avni-server), build_version
# (avni-webapp, rules-server, which already wrote it for the app's version).
for f in build_job_number build_version; do
  [ -z "$num" ] && [ -f "$(dirname "$file")/$f" ] && num=$(tr -dc 0-9 < "$(dirname "$file")/$f")
done
if [ -z "$num" ]; then
  [ -n "${CIRCLE_WORKFLOW_ID:-}" ] || why "no CIRCLE_WORKFLOW_ID"
  num=$(curl -fsS --max-time 30 "$api/workflow/$CIRCLE_WORKFLOW_ID/job" | jq -r --arg j "$job" '[.items[] | select(.name==$j) | .job_number][0] // empty') || why "workflow job list not readable"
fi
[ -n "$num" ] || why "no '$job' job in this workflow"
url="" token="" pages=0
while :; do
  pages=$((pages+1)); [ $pages -le 10 ] || why "more than 10 artifact pages for job $num"
  page=$(curl -fsS --max-time 30 "$api/project/gh/avniproject/$repo/$num/artifacts${token:+?page-token=$token}") || why "artifact list for job $num not readable"
  url=$(echo "$page" | jq -r --arg n "$name" '[.items[] | select((.path | split("/") | last) == $n) | .url][0] // empty')
  token=$(echo "$page" | jq -r '.next_page_token // empty')
  [ -n "$url" ] || [ -z "$token" ] && break
done
[ -n "$url" ] || why "job $num stored no artifact named $name"
sha=$(sha256sum "$file" | cut -d' ' -f1)
[ ${#sha} -eq 64 ] || why "sha256 of $file not computed"
echo "ci-pull-env: servers will download $name from build job $num" >&2
printf 'export %s_URL=%q\nexport %s_SHA256=%s\n' "$prefix" "$url" "$prefix" "$sha"
