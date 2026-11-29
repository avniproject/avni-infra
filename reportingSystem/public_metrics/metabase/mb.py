"""Minimal Metabase API client for the feature usage pages (avniproject/avni-product-ops#331).
The admin API key is read from a dotenv-style file named by METABASE_ENV_FILE (a line
`metabase=<key>`), default ~/.avni-conductor/metabase.env. Never commit the key."""
import json, os, re, urllib.request

ENV = os.path.expanduser(os.environ.get("METABASE_ENV_FILE", "~/.avni-conductor/metabase.env"))
KEY = next(l.split("=", 1)[1].strip().strip("\"'") for l in open(ENV) if re.match(r"\s*metab[a-z_]*\s*=", l, re.I))
BASE = os.environ.get("METABASE_URL", "https://reporting.avniproject.org") + "/api"


def call(method, path, body=None):
    req = urllib.request.Request(BASE + path, method=method,
                                 headers={"x-api-key": KEY, "Content-Type": "application/json"},
                                 data=json.dumps(body).encode() if body is not None else None)
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            t = r.read()
            return json.loads(t) if t else None
    except urllib.error.HTTPError as e:
        raise SystemExit(f"{method} {path} -> {e.code}: {e.read()[:500]}")
