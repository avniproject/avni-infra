#!/usr/bin/env python3
"""Emit the extra-vars JSON the tanuhsamvit playbooks need, secrets included.

Same shape and same reasons as vapt-extra-vars.py: secrets are fetched with the AWS CLI before
Ansible starts, because boto3 inside a forked Ansible worker segfaults on macOS.

    AVNI_TOFU_DIR=../provision/tofu/envs/tanuhsamvit python3 scripts/tanuhsamvit-extra-vars.py > extra-vars.json

Generated secrets live in SSM under /avni/tanuhsamvit/ and are created here on first use, with
put-parameter without --overwrite, so an existing value is never replaced: Superset's secret key
must stay stable for the data encrypted with it, and the database passwords are already set on
their roles.

The variables carry a tsv_ prefix (tanuhsamvit), as group_vars/tanuhsamvit_vars.yml expects.

OUTPUT IS SECRET. The caller writes it to a file created under umask 077.
"""
import base64
import json
import os
import secrets
import subprocess
import sys

REGION = os.environ.get("AVNI_REGION", "ap-south-1")
PREFIX = "/avni/tanuhsamvit"
VAR_PREFIX = "tsv_"

# name -> generator. Passwords are hex so they need no quoting in an env file, a JDBC URL or SQL.
GENERATED = {
    "superset-db-password": lambda: secrets.token_hex(24),
    "superset-secret-key": lambda: secrets.token_hex(32),
    "superset-admin-password": lambda: secrets.token_hex(16),
    # AVNI_DEFAULT_ORG_USER_DB_PASSWORD: avni-server gives each organisation's database role this
    # password when it creates the organisation.
    "default-org-user-db-password": lambda: secrets.token_hex(24),
    # The avni_int role's password (tanuhsamvit-db-bootstrap.sql sets it).
    "integration-db-password": lambda: secrets.token_hex(24),
    # upload-user's Cognito password, set by provision/scripts/upload-user.sh. The rules server
    # signs in as upload-user with it during CSV uploads.
    "upload-user-password": lambda: "Up1-" + secrets.token_hex(12),
    # avni-server's master keys (OPENCHS_MODEL_KEY_ENCRYPTION_KEY, OPENCHS_STORAGE_CREDENTIALS_KEY):
    # 32 random bytes, base64, as production's. They encrypt model keys and storage credentials
    # that organisations save, so a changed key makes those unreadable -- never rotate by hand.
    "model-key-encryption-key": lambda: base64.b64encode(secrets.token_bytes(32)).decode(),
    "storage-credentials-key": lambda: base64.b64encode(secrets.token_bytes(32)).decode(),
}


def run(*args: str, check: bool = True) -> subprocess.CompletedProcess:
    proc = subprocess.run(list(args), capture_output=True, text=True)
    if check and proc.returncode != 0:
        sys.exit(f"{' '.join(args[:3])} failed: {proc.stderr.strip()}")
    return proc


def tofu_output(name: str) -> str:
    out = run("tofu", f"-chdir={os.environ['AVNI_TOFU_DIR']}", "output", "-raw", name).stdout.strip()
    if not out or out == "null":
        sys.exit(f"tofu output {name} is empty -- is the environment applied?")
    return out


def param(name: str) -> str:
    return run("aws", "ssm", "get-parameter", "--name", name, "--with-decryption",
               "--region", REGION, "--query", "Parameter.Value", "--output", "text").stdout.strip()


def required_param(name: str) -> str:
    value = param(name)
    if not value:
        sys.exit(f"{name} is empty or missing -- see docs/tanuhsamvit.md, Monitoring")
    return value


def ensure_param(short: str) -> str:
    name = f"{PREFIX}/{short}"
    got = run("aws", "ssm", "get-parameter", "--name", name, "--with-decryption",
              "--region", REGION, "--query", "Parameter.Value", "--output", "text", check=False)
    if got.returncode == 0:
        return got.stdout.strip()
    if "ParameterNotFound" not in got.stderr:
        sys.exit(f"reading {name} failed: {got.stderr.strip()}")
    # Handed to the CLI in a JSON input file readable only by this user, never on a command line,
    # where ps would show it.
    value = GENERATED[short]()
    payload = json.dumps({"Name": name, "Type": "SecureString", "Value": value})
    path = os.path.join(os.environ.get("AVNI_WORK", "/tmp"), f".put-{short}.json")
    old = os.umask(0o077)
    try:
        with open(path, "w") as f:
            f.write(payload)
        run("aws", "ssm", "put-parameter", "--cli-input-json", f"file://{path}", "--region", REGION)
    finally:
        os.umask(old)
        os.remove(path)
    print(f"created {name}", file=sys.stderr)
    return value


def main() -> None:
    db_host = tofu_output("db_endpoint").split(":")[0]
    secret_json = run("aws", "secretsmanager", "get-secret-value",
                      "--secret-id", tofu_output("db_master_secret_arn"), "--region", REGION,
                      "--query", "SecretString", "--output", "text").stdout
    out = {
        "tsv_db_host": db_host,
        "tsv_db_password": json.loads(secret_json)["password"],
        "tsv_media_bucket": tofu_output("media_bucket"),
        "tsv_media_access_key": param(f"{PREFIX}/media-access-key-id"),
        "tsv_media_secret_key": param(f"{PREFIX}/media-secret-access-key"),
        "tsv_cognito_user_pool_id": tofu_output("cognito_user_pool_id"),
        "tsv_cognito_client_id": tofu_output("cognito_client_id"),
        # Copied by hand from the load test's /avni/loadtest/newrelic-license-key: tanuhsamvit
        # reports to the same New Relic account (8563864, EU, named Tanuh Samvit).
        "tsv_newrelic_license_key": required_param(f"{PREFIX}/newrelic-license-key"),
    }
    for short in GENERATED:
        out[VAR_PREFIX + short.replace("-", "_")] = ensure_param(short)
    json.dump(out, sys.stdout)


if __name__ == "__main__":
    main()
