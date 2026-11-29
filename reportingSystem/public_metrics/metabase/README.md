# Feature usage pages in Metabase

Built 27 to 29 Nov 2026 for avniproject/avni-product-ops#331. Collection 2093, "Feature usage (team)", open to Administrators only. Dashboards 990 (summary), 991 (top organisations) and 992 (organisation detail). Seven native questions on connection 375, "Avni metrics (prod, read-only)", reading `public_metrics` (`../feature_usage.sql`).

To change a question or a page, edit `build.py` or `dash.py` and re-run. Both update in place by name. `build.py` needs `state.json` with the collection id; `dash.py` needs `lists.json`, which `lists.py` writes.

    export METABASE_ENV_FILE=~/.avni-conductor/metabase.env
    python3 lists.py
    python3 build.py
    python3 dash.py

`state.json` holds the collection, question and dashboard ids. `lists.json` holds the feature and measure names for the dropdowns. Both are written locally and not committed.

Access: every client group in Metabase has view access on connection 375 through the All Users default. None can write queries on it. So the collection's Administrators-only setting is what keeps these pages to the team. Do not move these questions into a shared collection.
