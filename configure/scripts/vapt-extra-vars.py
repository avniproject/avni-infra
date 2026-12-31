#!/usr/bin/env python3
"""Emit the extra-vars JSON the VAPT playbooks need, secrets included.

Same shape and same reasons as loadtest-extra-vars.py: secrets are fetched with the AWS CLI
before Ansible starts, because boto3 inside a forked Ansible worker segfaults on macOS.

    AVNI_TOFU_DIR=../provision/tofu/envs/vapt python3 scripts/vapt-extra-vars.py > extra-vars.json

Generated secrets -- the reporting databases' passwords, Metabase's encryption key, Superset's
secret key and admin password -- live in SSM under /avni/vapt/ and are created here on first use.
put-parameter without --overwrite, so an existing value is never replaced: Metabase's encryption
key and Superset's secret key must stay stable for the data encrypted with them.

OUTPUT IS SECRET. The caller writes it to a file created under umask 077.
"""
import base64
import json
import os
import secrets
import subprocess
import sys

REGION = os.environ.get("AVNI_REGION", "ap-south-1")
PREFIX = "/avni/vapt"

# name -> generator. Passwords are hex so they need no quoting in an env file, a JDBC URL or SQL.
GENERATED = {
    "metabase-db-password": lambda: secrets.token_hex(24),
    "metabase-encryption-key": lambda: secrets.token_hex(32),
    "superset-db-password": lambda: secrets.token_hex(24),
    "superset-secret-key": lambda: secrets.token_hex(32),
    "superset-admin-password": lambda: secrets.token_hex(16),
    # AVNI_DEFAULT_ORG_USER_DB_PASSWORD: avni-server gives each organisation's database role this
    # password when it creates the organisation, and Metabase's per-organisation connections log in
    # with it.
    "default-org-user-db-password": lambda: secrets.token_hex(24),
    # avni-server's OPENCHS_MODEL_KEY_ENCRYPTION_KEY: 32 random bytes, base64, as production's. It
    # encrypts the saved keys of downloadable AI models, so a changed key makes them unreadable.
    "model-key-encryption-key": lambda: base64.b64encode(secrets.token_bytes(32)).decode(),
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
        "vapt_db_host": db_host,
        "vapt_db_password": json.loads(secret_json)["password"],
        "vapt_media_bucket": tofu_output("media_bucket"),
        "vapt_media_access_key": param(f"{PREFIX}/media-access-key-id"),
        "vapt_media_secret_key": param(f"{PREFIX}/media-secret-access-key"),
        "vapt_cognito_user_pool_id": tofu_output("cognito_user_pool_id"),
        "vapt_cognito_client_id": tofu_output("cognito_client_id"),
    }
    for short in GENERATED:
        out["vapt_" + short.replace("-", "_")] = ensure_param(short)
    # Set by hand once Metabase is set up (Admin > API keys); optional until then.
    api_key = run("aws", "ssm", "get-parameter", "--name", f"{PREFIX}/metabase-api-key",
                  "--with-decryption", "--region", REGION, "--query", "Parameter.Value",
                  "--output", "text", check=False)
    if api_key.returncode == 0:
        out["vapt_metabase_api_key"] = api_key.stdout.strip()
    json.dump(out, sys.stdout)


if __name__ == "__main__":
    main()
