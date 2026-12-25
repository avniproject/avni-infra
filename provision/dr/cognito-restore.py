#!/usr/bin/env python3
"""Restore a Cognito user pool from a cognito-export.sh export into a new pool.

    provision/dr/cognito-restore.py <export-dir> <region> <new-pool-name> <import-role-arn>

Creates the pool with the same settings and custom attributes, the same app clients
and groups, imports every user through a Cognito CSV import job, puts group members
back and disables the users that were disabled. Writes the new ids to
<export-dir>/restore-result.json. No invitation or verification message is sent:
CSV imports never send one.

Passwords do not come back. Imported users are in RESET_REQUIRED and must reset
their password (or an admin sets one with admin-set-user-password).

Uses only the aws CLI and the standard library.
"""
import csv
import json
import os
import subprocess
import sys
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor

export_dir, region, pool_name, import_role_arn = sys.argv[1:5]


def aws(*args, parse=True):
    p = subprocess.run(["aws", *args, "--region", region, "--output", "json"],
                       capture_output=True, text=True)
    if p.returncode != 0:
        raise subprocess.CalledProcessError(p.returncode, args[:2], p.stdout, p.stderr.strip())
    out = p.stdout
    return json.loads(out) if parse and out.strip() else out


def load(name):
    with open(os.path.join(export_dir, name)) as f:
        return json.load(f)


timings = {}
t0 = time.time()
src = load("pool.json")["UserPool"]

# --- pool --------------------------------------------------------------------
custom_schema = [
    {k: a[k] for k in ("Name", "AttributeDataType", "Mutable", "Required",
                       "StringAttributeConstraints", "NumberAttributeConstraints") if k in a}
    | {"Name": a["Name"].removeprefix("custom:")}
    for a in src["SchemaAttributes"] if a["Name"].startswith("custom:")
]
# Cognito requires the standard 'email' attribute to be marked required at creation
# when the source pool had it required.
required_std = [{"Name": a["Name"], "AttributeDataType": a["AttributeDataType"],
                 "Mutable": a.get("Mutable", True), "Required": True}
                for a in src["SchemaAttributes"]
                if a.get("Required") and not a["Name"].startswith("custom:") and a["Name"] != "sub"]

policies = src["Policies"]
policies.pop("SignInPolicy", None)  # only valid on ESSENTIALS/PLUS; source is LITE
create = {
    "PoolName": pool_name,
    "Policies": policies,
    "AutoVerifiedAttributes": src.get("AutoVerifiedAttributes", []),
    "MfaConfiguration": src["MfaConfiguration"],
    # UnusedAccountValidityDays is legacy: new pools only accept
    # Policies.PasswordPolicy.TemporaryPasswordValidityDays, which carries the same value.
    "AdminCreateUserConfig": {k: v for k, v in src["AdminCreateUserConfig"].items()
                              if k != "UnusedAccountValidityDays"},
    "DeviceConfiguration": src["DeviceConfiguration"],
    "VerificationMessageTemplate": src["VerificationMessageTemplate"],
    "Schema": required_std + custom_schema,
    "DeletionProtection": "INACTIVE",
    "UserPoolTags": {"Purpose": "dr-drill", "SourcePool": src["Id"]},
}
if "SmsConfiguration" in src:
    sms = dict(src["SmsConfiguration"])
    sms["SnsRegion"] = region  # the source region's SNS may be the thing that is down
    create["SmsConfiguration"] = sms
# EmailConfiguration is left on the Cognito default: the source uses an SES identity
# verified only in us-east-1. Avni's sign-in does not send email.
with open(os.path.join(export_dir, "create-pool-input.json"), "w") as f:
    json.dump(create, f)
pool = aws("cognito-idp", "create-user-pool", "--cli-input-json",
           f"file://{os.path.join(export_dir, 'create-pool-input.json')}")["UserPool"]
pool_id = pool["Id"]
print("pool", pool_id)

# --- clients -----------------------------------------------------------------
clients = {}
for name in sorted(os.listdir(export_dir)):
    if not name.startswith("client-"):
        continue
    c = load(name)["UserPoolClient"]
    args = ["cognito-idp", "create-user-pool-client", "--user-pool-id", pool_id,
            "--client-name", c["ClientName"],
            "--refresh-token-validity", str(c.get("RefreshTokenValidity", 30))]
    if c.get("ClientSecret"):
        args.append("--generate-secret")
    if c.get("ExplicitAuthFlows"):
        args += ["--explicit-auth-flows", *c["ExplicitAuthFlows"]]
    if c.get("AccessTokenValidity"):
        args += ["--access-token-validity", str(c["AccessTokenValidity"])]
    if c.get("IdTokenValidity"):
        args += ["--id-token-validity", str(c["IdTokenValidity"])]
    if c.get("TokenValidityUnits"):
        args += ["--token-validity-units", json.dumps(c["TokenValidityUnits"])]
    if c.get("PreventUserExistenceErrors"):
        args += ["--prevent-user-existence-errors", c["PreventUserExistenceErrors"]]
    new = aws(*args)["UserPoolClient"]
    clients[c["ClientName"]] = {"old": c["ClientId"], "new": new["ClientId"]}
print("clients", clients)

# --- groups ------------------------------------------------------------------
groups = load("groups.json")["Groups"]
for g in groups:
    args = ["cognito-idp", "create-group", "--user-pool-id", pool_id, "--group-name", g["GroupName"]]
    if g.get("Description"):
        args += ["--description", g["Description"]]
    if g.get("Precedence") is not None:
        args += ["--precedence", str(g["Precedence"])]
    aws(*args)
timings["pool_clients_groups_s"] = round(time.time() - t0)

# --- users: CSV import -------------------------------------------------------
t1 = time.time()
header = aws("cognito-idp", "get-csv-header", "--user-pool-id", pool_id)["CSVHeader"]
# Cognito exports no password hashes, and the job fails if this column is present
# without a hashing algorithm.
header = [c for c in header if c != "password_hash"]
users = load("users.json")["Users"]
skipped_no_email = 0
csv_path = os.path.join(export_dir, "import.csv")
with open(csv_path, "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(header)
    for u in users:
        attrs = {a["Name"]: a["Value"] for a in u["Attributes"]}
        if not attrs.get("email"):
            skipped_no_email += 1
            continue
        if any(ch in u["Username"] for ch in ',"'):
            continue  # Cognito's CSV parser ignores quoting; cognito-reconcile.py creates these
        if "true" not in (attrs.get("email_verified"), attrs.get("phone_number_verified")):
            continue  # the import rejects these; cognito-reconcile.py creates them
        row = []
        for col in header:
            if col == "cognito:username":
                row.append(u["Username"])
            elif col == "cognito:mfa_enabled":
                row.append("false")
            elif col in ("email_verified", "phone_number_verified"):
                row.append(attrs.get(col, "false").lower())
            else:
                row.append(attrs.get(col, ""))
        w.writerow(row)
os.chmod(csv_path, 0o600)

job = aws("cognito-idp", "create-user-import-job", "--user-pool-id", pool_id,
          "--job-name", f"{pool_name}-import", "--cloud-watch-logs-role-arn", import_role_arn)["UserImportJob"]
req = urllib.request.Request(job["PreSignedUrl"], data=open(csv_path, "rb").read(), method="PUT",
                             headers={"x-amz-server-side-encryption": "aws:kms"})
urllib.request.urlopen(req).read()
aws("cognito-idp", "start-user-import-job", "--user-pool-id", pool_id, "--job-id", job["JobId"])
while True:
    j = aws("cognito-idp", "describe-user-import-job", "--user-pool-id", pool_id,
            "--job-id", job["JobId"])["UserImportJob"]
    if j["Status"] not in ("Created", "Pending", "InProgress"):
        break
    time.sleep(20)
print("import", j["Status"], "imported", j.get("ImportedUsers"), "failed", j.get("FailedUsers"),
      "skipped", j.get("SkippedUsers"), "no-email (not sent)", skipped_no_email)
timings["user_import_s"] = round(time.time() - t1)

# --- users the CSV import rejected, then group members ----------------------
t2 = time.time()
subprocess.run([sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), "cognito-reconcile.py"),
                export_dir, region, pool_id], check=True)
timings["reconcile_s"] = round(time.time() - t2)

# --- disabled users ----------------------------------------------------------
t2 = time.time()
disabled = [u["Username"] for u in users if not u["Enabled"] and
            {a["Name"]: a["Value"] for a in u["Attributes"]}.get("email")]


def disable(name):
    for attempt in range(5):
        try:
            aws("cognito-idp", "admin-disable-user", "--user-pool-id", pool_id, "--username", name, parse=False)
            return True
        except subprocess.CalledProcessError:
            time.sleep(2 ** attempt)  # throttling
    return False


with ThreadPoolExecutor(max_workers=8) as ex:
    disable_failed = sum(1 for ok in ex.map(disable, disabled) if not ok)
timings["disable_s"] = round(time.time() - t2)
timings["total_s"] = round(time.time() - t0)

result = {"pool_id": pool_id, "region": region, "clients": clients, "import_job": j["JobId"],
          "import_status": j["Status"], "imported": j.get("ImportedUsers"),
          "failed": j.get("FailedUsers"), "skipped_no_email": skipped_no_email,
          "disabled": len(disabled) - disable_failed, "disable_failed": disable_failed,
          "timings": timings}
with open(os.path.join(export_dir, "restore-result.json"), "w") as f:
    json.dump(result, f, indent=2)
print(json.dumps(result, indent=2))
