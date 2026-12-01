import os, sys, json, uuid
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mb import call
st = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "state.json"))); CID = st["collection"]; C = st["cards"]
lists = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "lists.json")))
features_used = sorted({r[0] for r in lists["used"]})
measures = sorted({r[1] for r in lists["used"]})
setup_features = sorted({r[1] for r in lists["setup"]})
r = call("POST", "/dataset", {"database": 375, "type": "native",
         "native": {"query": "select organisation_name from public_metrics.v_live_orgs order by 1"}})
org_names = [row[0] for row in r["data"]["rows"]]  # goes into Metabase config only, never printed

def param(slug, name, typ="string/=", values=None, default=None):
    p = {"id": "fu_" + slug, "name": name, "slug": slug, "type": typ,
         "sectionId": "string" if typ.startswith("string") else "number"}
    if values:
        p.update({"values_source_type": "static-list", "values_source_config": {"values": values}, "values_query_type": "list"})
    if default is not None:
        p["default"] = [default]
    return p

def m(p, card, tag):
    return {"parameter_id": p["id"], "card_id": C[card], "target": ["variable", ["template-tag", tag]]}

SOURCES = """**Work in progress**

## Where these numbers come from

- We measure only organisations with category **Production** and status **Live**. Every number is a count per organisation; no names or records are shown.
- **Data:** `public_metrics` schema of the production database
- **Role:** `avni_metrics_reader`
- `public_metrics` was created on 10 Nov 2026 after the Metabase incident, for the website numbers. This dashboard added one table and nine views to it (avni-product-ops#331).
- **`v_usage_monthly`** is a plain view: it is recomputed every time a page loads. It joins two sources:
  - **`v_feature_activity_monthly`**, a plain view counting activity tables live: comments, attendance, video, relationships, assignment, tasks, broadcast, approvals, messaging, rule failures. Always current, last 24 months.
  - **`usage_daily`**, a table filled **once a night at 03:00 IST** by the job `avni-usage-metrics-logs` / `avni-usage-metrics-db`: web saves, images opened on the web and web voids from the web firewall log; records sent from phones from sync records; checklist items; media files from a daily S3 inventory.
- **`v_feature_setup`** is a plain view of what each organisation has switched on or configured, always current.
- **How far back each measure goes, and why:**
  - *Saved on the web*, *Images opened on the web*, *Records voided on the web*: from **5 Sep 2026**. Source: web firewall log `aws-waf-logs-ddos-blocked` (CloudWatch), which holds data from that date. Counted from the data entry app's own endpoints, which only the web app calls: saves are `POST /web/individuals`, `/web/programEnrolments`, `/web/programEncounters`, `/web/encounters`; images opened are `GET /media/signedUrl` and `POST /media/signedUrls`; voids are `DELETE /web/subject|encounter|programEnrolment|programEncounter/{uuid}`. Each request is credited to the organisation whose users carry that username's suffix (the text after `@`), which is not the organisation's name. Only requests from a browser are counted; the Android app and integrations call some of the same endpoints. These count requests made, not only successful ones. Checked against the load balancer log for 30 Nov 2026: all web saves and voids succeeded, and browser image requests succeeded 99.9% of the time.
  - *Sent from phones* (subjects, enrolments, visits): from **1 Dec 2024**. Source: `public.sync_telemetry`, the `done` counts in `entity_status -> 'push'` for Individual, ProgramEnrolment, Encounter and ProgramEncounter. **Not from the firewall log:** the phone app sends records to different endpoints (without `/web`) whose requests carry only a login token, while each sync row already records the organisation and how many records the phone sent. Start date chosen for the backfill; the records go further back.
  - *Checklist items completed*: from **1 Dec 2024**. Source: `public.checklist_item` by `completion_date`, counted one day at a time by the nightly job. Same backfill choice.
  - *Files added*: from **1 Dec 2024**. Source: each file's upload date (`LastModifiedDate`) in the daily S3 inventory of `prod-user-media`. Files deleted since are not counted.
  - *Files stored*: from **28 Nov 2026**. Source: the daily S3 inventory of `prod-user-media`, a snapshot of each day. Earlier totals cannot be rebuilt.
  - Comments, attendance, video, relationships, assignment, tasks, broadcast, approvals, messaging, rule failures: the **last 24 months**, rolling. Source: counted live by `public_metrics.v_feature_activity_monthly` from `comment`, `comment_thread`, `session`, `attendance_record`, `video_telemetric`, `individual_relationship`, `user_subject_assignment`, `task`, `news`, `manual_message`, `entity_approval_status`, `message_request_queue`, `rule_failure_telemetry` and `rule_failure_log` (all `public`).
  - Set-up features: **current state only**, no history. Source: `public_metrics.v_feature_setup` over `organisation_config.settings` and the configuration tables.
- Code: avni-infra `reportingSystem/public_metrics/` and `provision/usage-metrics/`. Design: avni-product-ops `analysis/feature-usage-dashboard/`."""


def text(row, col, sx, sy, md):
    return ("__text__", row, col, sx, sy, md)


def dashboard(name, desc, params, cards):
    existing = [d for d in call("GET", f"/collection/{CID}/items?models=dashboard")["data"] if d["name"] == name]
    did = existing[0]["id"] if existing else call("POST", "/dashboard", {"name": name, "description": desc, "collection_id": CID})["id"]
    dashcards = []
    for i, (card, row, col, sx, sy, maps) in enumerate(cards):
        if card == "__text__":
            dashcards.append({"id": -(i + 1), "card_id": None, "row": row, "col": col, "size_x": sx, "size_y": sy,
                              "parameter_mappings": [],
                              "visualization_settings": {"virtual_card": {"name": None, "display": "text",
                                                                          "visualization_settings": {},
                                                                          "dataset_query": {}, "archived": False},
                                                         "text": maps}})
            continue
        viz = {}
        if isinstance(maps, tuple):  # (mappings, click behaviour)
            maps, viz = maps[0], {"click_behavior": maps[1]}
        dashcards.append({"id": -(i + 1), "card_id": C[card], "row": row, "col": col, "size_x": sx, "size_y": sy,
                          "parameter_mappings": maps, "visualization_settings": viz})
    call("PUT", f"/dashboard/{did}", {"parameters": params, "dashcards": dashcards, "description": desc})
    return did

D = {}
sm = param("months", "Months", "number/=", default=3)
sf = param("feature", "Feature", values=features_used, default="Comments")
sme = param("measure", "Measure", values=measures, default="Comments written")
st_ = param("top", "How many", "number/=", default=5)
# Clicking a row in "Features used" sets Feature and Measure, so the drill-down follows it.
click = {"type": "crossfilter", "parameterMapping": {
    sf["id"]: {"id": sf["id"], "source": {"type": "column", "id": "Feature", "name": "Feature"},
               "target": {"type": "parameter", "id": sf["id"]}},
    sme["id"]: {"id": sme["id"], "source": {"type": "column", "id": "Measure", "name": "Measure"},
                "target": {"type": "parameter", "id": sme["id"]}}}}
D["summary"] = dashboard("Feature usage: summary",
    "Which features live organisations have set up and used, who leans on the web, and a drill-down into any one measure. avni-product-ops#331.",
    [sm, sf, sme, st_],
    [text(0, 0, 24, 19, SOURCES),
     text(19, 0, 24, 2, "### Over the last *Months* full months\nThe current month is left out because it is not finished. Click a row in *Features used* to drill into that measure below."),
     ("used_summary", 21, 0, 12, 10, ([m(sm, "used_summary", "months")], click)),
     ("setup_summary", 21, 12, 12, 10, []),
     text(31, 0, 24, 3, "### Web against phone\nOrganisations ranked by the share of subjects, enrolments and visits saved from the data entry app. *Saved on the web* comes from the firewall log (`/web` save endpoints, from 5 Sep 2026); *Sent from phones* comes from `public.sync_telemetry`. Both count edits as well as new records."),
     ("dea_vs_phone", 34, 0, 24, 9, [m(sm, "dea_vs_phone", "months")]),
     text(43, 0, 24, 2, "### Drill down: one measure over the months\nPick a *Feature* and *Measure* (or click a row above). *How many* sets how many organisations get their own line."),
     ("trend_measure", 45, 0, 12, 9, [m(sf, "trend_measure", "feature"), m(sme, "trend_measure", "measure"), m(sm, "trend_measure", "months")]),
     ("trend_orgs", 45, 12, 12, 9, [m(sf, "trend_orgs", "feature"), m(sme, "trend_orgs", "measure"), m(sm, "trend_orgs", "months"), m(st_, "trend_orgs", "top")]),
     ("trend_orgs_table", 54, 0, 24, 7, [m(sf, "trend_orgs_table", "feature"), m(sme, "trend_orgs_table", "measure"), m(sm, "trend_orgs_table", "months"), m(st_, "trend_orgs_table", "top")])])

pf = param("feature", "Feature", values=features_used, default="Comments")
pm = param("measure", "Measure", values=measures, default="Comments written")
pmo = param("months", "Months", "number/=", default=3)
pt = param("top", "How many", "number/=", default=5)
ps = param("setup_feature", "Set-up feature", values=setup_features, default="Calendars")
D["top"] = dashboard("Feature usage: top organisations",
    "Pick a feature and measure to see the organisations using it most; pick a set-up feature to see who has the most of it.",
    [pf, pm, pmo, pt, ps],
    [text(0, 0, 24, 4, "**Work in progress**\n\n### How to use\nPick a **Feature** and a **Measure** (the measure must belong to the feature) to rank organisations by use over the last **Months** full months. Pick a **Set-up feature** to rank organisations by how much of it they have configured. For *Files stored* the highest month is shown, not a sum. Where the numbers come from: see *Feature usage: summary*."),
     ("top_used", 4, 0, 12, 9, [m(pf, "top_used", "feature"), m(pm, "top_used", "measure"),
                                 m(pmo, "top_used", "months"), m(pt, "top_used", "top")]),
     ("top_setup", 4, 12, 12, 9, [m(ps, "top_setup", "setup_feature"), m(pt, "top_setup", "top")])])

po = param("organisation", "Organisation", values=org_names, default="Goonj")
pf2 = param("feature", "Feature", values=features_used, default="Data entry app against the phone")
D["org"] = dashboard("Feature usage: organisation detail",
    "One organisation: its use of a feature month by month, and everything it has set up.",
    [po, pf2],
    [text(0, 0, 24, 4, "**Work in progress**\n\n### How to use\nPick an **Organisation** and a **Feature** to see each of its measures month by month; the table on the right lists everything that organisation has set up. Months with no use show no point. Where the numbers come from: see *Feature usage: summary*."),
     ("org_monthly", 4, 0, 16, 9, [m(po, "org_monthly", "organisation"), m(pf2, "org_monthly", "feature")]),
     ("org_setup", 4, 16, 8, 9, [m(po, "org_setup", "organisation")])])

json.dump({**st, "dashboards": D}, open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "state.json"), "w"))
for k, d in D.items():
    print(k, f"https://reporting.avniproject.org/dashboard/{d}")
