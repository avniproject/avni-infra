"""SQLite migration: users at risk. Builds the Administrators-only collection "SQLite migration (team)",
three questions and one dashboard. Re-run to update in place (matched by name).

    METABASE_ENV_FILE=~/.avni-conductor/metabase.env python3 sqlite_dash.py

Reads public_metrics.v_sqlite_readiness_users / _orgs (../sqlite_readiness.sql). The users view returns
staff usernames: never move these questions into a shared collection. Whoever runs this script does not
need to read the user rows; it prints only ids and row counts.
"""
import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mb import call

DB = 375
NAME = "SQLite migration (team)"
STATE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "sqlite_state.json")

# 1. Collection, Administrators only
coll = next((c for c in call("GET", "/collection") if c.get("name") == NAME and not c.get("archived")), None)
if not coll:
    coll = call("POST", "/collection", {"name": NAME, "parent_id": None,
                "description": "Users whose phones may not have room for the SQLite copy of their Realm database. Administrators only: lists staff usernames."})
CID = coll["id"]
g = call("GET", "/collection/graph")
changes = {gid: {str(CID): "none"} for gid in g["groups"] if gid != "2"}
changes["2"] = {str(CID): "write"}
call("PUT", "/collection/graph", {"revision": g["revision"], "groups": changes})


def tag(name, display):
    return {"id": name, "name": name, "display-name": display, "type": "text", "required": False}


def card(name, sql, tags=(), desc=None, display="table"):
    body = {"name": name, "collection_id": CID, "display": display, "description": desc,
            "dataset_query": {"database": DB, "type": "native",
                              "native": {"query": sql, "template-tags": {t["name"]: t for t in tags}}},
            "visualization_settings": {}}
    existing = [c for c in call("GET", f"/collection/{CID}/items?models=card")["data"] if c["name"] == name]
    if existing:
        call("PUT", f"/card/{existing[0]['id']}", body)
        return existing[0]["id"]
    return call("POST", "/card", body)["id"]


ORG = tag("organisation", "Organisation")
C = {}
C["orgs"] = card("Organisations: users by readiness", """
select organisation_name as "Organisation", users_at_risk as "At risk", users_ok as "OK",
       users_on_sqlite as "On SQLite", users_unknown as "Unknown",
       median_db_mb as "Median Realm size (MB)", max_db_mb as "Largest Realm size (MB)",
       least_headroom_mb as "Least headroom (MB)", sync_fail_pct as "Syncs not completed %",
       p90_sync_seconds as "Slowest 10% of syncs take (s)"
from public_metrics.v_sqlite_readiness_orgs
where 1 = 1 [[and organisation_name = {{organisation}}]]
order by users_at_risk desc, max_db_mb desc nulls last""", [ORG],
    desc="Per organisation: users by status, Realm sizes, and sync health over 60 days.")

C["at_risk"] = card("Users at risk", """
select organisation_name as "Organisation", username as "Username", db_mb as "Realm size (MB)",
       free_mb as "Free space (MB)", needed_mb as "Needed (MB)", headroom_mb as "Short by (MB)",
       reading_date as "Reading from sync on", app_version as "App version"
from public_metrics.v_sqlite_readiness_users
where status = 'at risk' [[and organisation_name = {{organisation}}]]
order by headroom_mb, organisation_name""", [ORG],
    desc="Realm users whose free space is below 1.1 x Realm size + 100 MB at their latest Realm sync.")

C["all_users"] = card("All users by status", """
select organisation_name as "Organisation", username as "Username", status as "Status",
       db_mb as "Realm size (MB)", free_mb as "Free space (MB)", needed_mb as "Needed (MB)",
       headroom_mb as "Headroom (MB)", reading_date as "Reading from sync on", last_sync as "Last sync",
       app_version as "App version"
from public_metrics.v_sqlite_readiness_users
where 1 = 1 [[and organisation_name = {{organisation}}]]
order by case status when 'at risk' then 1 when 'unknown' then 2 when 'ok' then 3 else 4 end,
         headroom_mb nulls last, organisation_name, username
limit 5000""", [ORG],
    desc="Every user of the organisation with a status: at risk, unknown, ok or on SQLite.")

# 2. Dashboard
r = call("POST", "/dataset", {"database": DB, "type": "native",
         "native": {"query": "select organisation_name from public_metrics.v_sqlite_readiness_orgs order by 1"}})
org_names = [row[0] for row in r["data"]["rows"]]  # organisation names only, never printed
p_org = {"id": "sq_organisation", "name": "Organisation", "slug": "organisation", "type": "string/=",
         "sectionId": "string", "values_source_type": "static-list",
         "values_source_config": {"values": org_names}, "values_query_type": "list"}

TEXT = """### Who is at risk
- A phone needs free space of at least **1.1 × its Realm database size + 100 MB** to make the SQLite copy
- Each user gets a status from their latest Realm reading in the last 60 days:
  - **at risk**: free space below that
  - **ok**: enough free space
  - **on SQLite**: their latest sync ran on SQLite, so already migrated
  - **unknown**: no Realm reading in the last 60 days; includes people who never sync, such as web-only admins
- Pick an **Organisation** to narrow every card; leave it empty for all

### Where the numbers come from
- **Data:** `public.sync_telemetry` and `public.users` of the production database, through `public_metrics.v_sqlite_readiness_users` and `v_sqlite_readiness_orgs`
- **Role:** `avni_metrics_reader`
- Sizes are `app_info.dbSize` and `device_info.freeDiskStorage`; free space is measured at the start of each sync
- Only Realm readings count, because SQLite phones before 18.3 report the Realm file's size
- Only organisations with category **Production** and status **Live**
- *Syncs not completed %* and *Slowest 10% of syncs* cover every sync in the last 60 days
- Current: recomputed on every page load. The organisations table takes about a minute and a half; the user lists take a few seconds
- Metabase shows up to 2,000 rows on screen; download the table to get every row"""

name = "SQLite migration: users at risk"
existing = [d for d in call("GET", f"/collection/{CID}/items?models=dashboard")["data"] if d["name"] == name]
did = existing[0]["id"] if existing else call("POST", "/dashboard", {"name": name, "collection_id": CID})["id"]


def m(card_key):
    return [{"parameter_id": p_org["id"], "card_id": C[card_key], "target": ["variable", ["template-tag", "organisation"]]}]


dashcards = [
    {"id": -1, "card_id": None, "row": 0, "col": 0, "size_x": 24, "size_y": 12, "parameter_mappings": [],
     "visualization_settings": {"virtual_card": {"name": None, "display": "text", "visualization_settings": {},
                                                 "dataset_query": {}, "archived": False}, "text": TEXT}},
    {"id": -2, "card_id": C["orgs"], "row": 12, "col": 0, "size_x": 24, "size_y": 8, "parameter_mappings": m("orgs"), "visualization_settings": {}},
    {"id": -3, "card_id": C["at_risk"], "row": 20, "col": 0, "size_x": 24, "size_y": 9, "parameter_mappings": m("at_risk"), "visualization_settings": {}},
    {"id": -4, "card_id": C["all_users"], "row": 29, "col": 0, "size_x": 24, "size_y": 10, "parameter_mappings": m("all_users"), "visualization_settings": {}},
]
call("PUT", f"/dashboard/{did}", {"parameters": [p_org], "dashcards": dashcards,
                                  "description": "Realm users whose phones may lack room for the SQLite copy."})
json.dump({"collection": CID, "cards": C, "dashboard": did}, open(STATE, "w"))
print(f"collection {CID}, dashboard https://reporting.avniproject.org/dashboard/{did}, cards {C}")
