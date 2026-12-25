#!/usr/bin/env python3
"""Create the users a CSV import could not, so the restored pool matches the export.

    provision/dr/cognito-reconcile.py <export-dir> <region> <pool-id>

The CSV import rejects two kinds of prod user:
  * usernames containing a comma (Cognito's CSV parser ignores quoting), and
  * users with neither phone_number_verified nor email_verified set to true.
This creates each missing user with admin-create-user and MessageAction=SUPPRESS
(no SMS or email), marking phone and email verified the way avni-server's
CognitoIdpService does when it creates a user, then disables the ones disabled in
the export and puts group members back. Usernames are never printed.
"""
import json
import os
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

export_dir, region, pool_id = sys.argv[1:4]


def aws(*args):
    p = subprocess.run(["aws", *args, "--region", region, "--output", "json"], capture_output=True, text=True)
    if p.returncode != 0:
        raise RuntimeError(p.stderr.strip().split(":")[0])  # error code only, no user data
    return json.loads(p.stdout) if p.stdout.strip() else None


t0 = time.time()
export = json.load(open(os.path.join(export_dir, "users.json")))["Users"]
present = {u["Username"] for u in aws("cognito-idp", "list-users", "--user-pool-id", pool_id)["Users"]}
missing = [u for u in export if u["Username"] not in present]
print(f"export {len(export)}, in pool {len(present)}, missing {len(missing)}")


def create(u):
    attrs = {a["Name"]: a["Value"] for a in u["Attributes"] if a["Name"] != "sub"}
    if not attrs.get("email"):
        return "no-email"
    if attrs.get("phone_number"):
        attrs["phone_number_verified"] = "true"
    attrs["email_verified"] = "true"
    args = ["cognito-idp", "admin-create-user", "--user-pool-id", pool_id, "--username", u["Username"],
            "--message-action", "SUPPRESS", "--user-attributes",
            json.dumps([{"Name": k, "Value": v} for k, v in attrs.items()])]
    for attempt in range(5):
        try:
            aws(*args)
            if not u["Enabled"]:
                aws("cognito-idp", "admin-disable-user", "--user-pool-id", pool_id, "--username", u["Username"])
            return "created"
        except RuntimeError as e:
            if "Throttl" not in str(e) and "TooManyRequests" not in str(e):
                return f"error: {e}"
            time.sleep(2 ** attempt)
    return "error: throttled"


with ThreadPoolExecutor(max_workers=4) as ex:
    results = list(ex.map(create, missing))
summary = {r: results.count(r) for r in set(results)}

for name in sorted(os.listdir(export_dir)):
    if name.startswith("group-") and name.endswith("-members.json"):
        group = name[len("group-"):-len("-members.json")]
        for m in json.load(open(os.path.join(export_dir, name)))["Users"]:
            try:
                aws("cognito-idp", "admin-add-user-to-group", "--user-pool-id", pool_id,
                    "--username", m["Username"], "--group-name", group)
            except RuntimeError as e:
                summary[f"group-add error: {e}"] = summary.get(f"group-add error: {e}", 0) + 1

summary["reconcile_s"] = round(time.time() - t0)
print(json.dumps(summary))
