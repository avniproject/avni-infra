import os, sys, json, uuid
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mb import call
st = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "state.json"))); CID = st["collection"]; C = st["cards"]
lists = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "lists.json")))
features_used = sorted({r[0] for r in lists["used"]})
measures = sorted({r[1] for r in lists["used"]})
feature_measures = sorted({f"{r[0]} · {r[1]}" for r in lists["used"]})
setup_features = sorted({f"{r[0]} · {r[1]}" for r in lists["setup"]})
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

- **Data:** `public_metrics` schema of the production database
- **Role:** `avni_metrics_reader`
- We measure only organisations with category **Production** and status **Live**. Every number is a count per organisation.

### How current each number is, and how far back it goes

| How it is counted | Feature · Measure | Source | How current | Goes back to |
|---|---|---|---|---|
| **Live**: a view over the live tables, recomputed on every page load | All set-up features, including *Rules* (rules on forms in use: `form`, `form_element_group`, `form_element`) | `v_feature_setup` over `organisation_config.settings` and the configuration tables | Current | Today's state only, no history |
| **Live**: a view over the live tables, recomputed on every page load | Comments, Calendars and attendance, Video playlist, Relationships, Assignment and tasks, Broadcast, Approvals, Messaging, Rule failures | `v_feature_activity_monthly` over `comment`, `comment_thread`, `session`, `attendance_record`, `video_telemetric`, `individual_relationship`, `user_subject_assignment`, `task`, `news`, `manual_message`, `entity_approval_status`, `message_request_queue`, `rule_failure_telemetry`, `rule_failure_log` | Current | Last 24 months, rolling |
| **Nightly** from the database into `usage_daily` (03:00 IST) | Mobile app · Subjects / Enrolments / Visits sent from phones | `public.sync_telemetry` (`done` counts in `entity_status -> 'push'`) | Up to yesterday | **1 Dec 2024**: a one-off backfill of 643 days, then nightly |
| **Nightly** from the database into `usage_daily` (03:00 IST) | Checklists · Checklist items completed | `public.checklist_item` by `completion_date` | Up to yesterday | **1 Dec 2024**: same backfill |
| **Nightly** from the web firewall log into `usage_daily` (03:00 IST) | Data entry app · Subjects / Enrolments / Visits saved on the web; Media · Images opened on the web; Voids · Records voided on the web | `aws-waf-logs-ddos-blocked` (CloudWatch) | Up to yesterday | **5 Sep 2026**: the oldest data the log holds |
| **Nightly** from the S3 media inventory into `usage_daily` (03:00 IST) | Media · Files added | Each file's upload date in the daily S3 inventory of `prod-user-media` | Up to yesterday | **1 Dec 2024**: a one-off history of 728 days from upload dates |
| **Nightly** from the S3 media inventory into `usage_daily` (03:00 IST) | Media · Files stored | The daily S3 inventory, a snapshot of each day | Up to yesterday | **28 Nov 2026**: the first inventory |

**Notes**

- Pages that count *full months* leave out the current month, because it is not finished.
- **Firewall-log counts**
  - Endpoints only the data entry app calls: saves are `POST /web/individuals`, `/web/programEnrolments`, `/web/programEncounters`, `/web/encounters`; images opened are `GET /media/signedUrl`; voids are `DELETE /web/subject|encounter|programEnrolment|programEncounter/{uuid}`
  - Only browser requests count; the Android app and integrations call some of the same endpoints
  - Each request is credited to the organisation whose users carry that username's suffix (the text after `@`), not by the organisation's name
  - They count requests made; checked on 30 Nov 2026, all web saves and voids succeeded and 99.9% of browser image requests did
  - About 1% of image requests carry no user and are left out
- **Mobile app counts**
  - **Data:** `public.sync_telemetry` of the production database
  - **Role:** `avni_metrics_writer` (the nightly job)
- **Files added** does not count files deleted since, because they are no longer in the inventory.
- `v_usage_monthly`, which most pages read, is a plain view that joins `v_feature_activity_monthly` with the monthly sums of `usage_daily`.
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
        if isinstance(maps, tuple):  # (mappings, click behaviour on the key column of a table)
            maps, viz = maps[0], {"column_settings": {'["name","Feature · Measure"]': {"click_behavior": maps[1]}}}
        dashcards.append({"id": -(i + 1), "card_id": C[card], "row": row, "col": col, "size_x": sx, "size_y": sy,
                          "parameter_mappings": maps, "visualization_settings": viz})
    call("PUT", f"/dashboard/{did}", {"parameters": params, "dashcards": dashcards, "description": desc})
    return did

D = {}
sm = param("months", "Months", "number/=", default=3)
sme = param("measure", "Feature · Measure", values=feature_measures, default="Comments · Comments written")
st_ = param("top", "How many", "number/=", default=5)
# Clicking a row in "Features used" sets Feature and Measure, so the drill-down follows it.
click = {"type": "crossfilter", "parameterMapping": {
    sme["id"]: {"id": sme["id"], "source": {"type": "column", "id": "Feature · Measure", "name": "Feature · Measure"},
                "target": {"type": "parameter", "id": sme["id"]}}}}
D["summary"] = dashboard("Feature usage: summary",
    "Which features live organisations have set up and used, who leans on the web, and a drill-down into any one measure. avni-product-ops#331.",
    [sm, sme, st_],
    [text(0, 0, 24, 27, SOURCES),
     text(27, 0, 24, 3, "### Over the last *n* Months\n- The current month is left out because it is not finished\n- Click a row in *Features used* (its *Feature · Measure* value) to drill into that measure below; or choose it in the *Feature · Measure* filter at the top"),
     ("used_summary", 30, 0, 12, 10, ([m(sm, "used_summary", "months")], click)),
     ("setup_summary", 30, 12, 12, 10, []),
     text(59, 0, 24, 4, "### Web against phone\n- Organisations ranked by the share of subjects, enrolments and visits saved from the data entry app\n- *Saved on the web*: firewall log, `/web` save endpoints, from 5 Sep 2026\n- *Sent from phones*: `public.sync_telemetry`\n- Both count edits as well as new records"),
     ("dea_vs_phone", 63, 0, 24, 9, [m(sm, "dea_vs_phone", "months")]),
     text(40, 0, 24, 3, "### Drill down: one measure over the months\n- Follows the *Feature · Measure* filter at the top, or a click in *Features used*\n- *How many* sets how many organisations get their own line"),
     ("trend_measure", 43, 0, 12, 9, [m(sme, "trend_measure", "measure"), m(sm, "trend_measure", "months")]),
     ("trend_orgs", 43, 12, 12, 9, [m(sme, "trend_orgs", "measure"), m(sm, "trend_orgs", "months"), m(st_, "trend_orgs", "top")]),
     ("trend_orgs_table", 52, 0, 24, 7, [m(sme, "trend_orgs_table", "measure"), m(sm, "trend_orgs_table", "months"), m(st_, "trend_orgs_table", "top")])])

pm = param("measure", "Feature · Measure", values=feature_measures, default="Comments · Comments written")
pmo = param("months", "Months", "number/=", default=3)
pt = param("top", "How many", "number/=", default=5)
ps = param("setup_feature", "Set-up feature", values=setup_features, default="Cards · Query cards")
D["top"] = dashboard("Feature usage: top organisations",
    "Pick a feature and measure to see the organisations using it most; pick a set-up feature to see who has the most of it.",
    [pm, pmo, pt, ps],
    [text(0, 0, 24, 9, "**Work in progress**\n\n### How to use\n- **Feature · Measure**: ranks organisations by use over the last *n* **Months**\n- **Set-up feature**: lists the organisations that have it, with how many items each has configured (for example cards or dashboards)\n- Some set-up features are only switched on or off, such as *Organisation settings · Draft save*; they have no items to count, so *Items set up* shows 1, meaning switched on\n- For *Files stored* the highest month is shown, not a sum\n- How current each number is, and how far back it goes: see the table at the top of *Feature usage: summary*\n- These five measures come from the web firewall log, so they start on 5 Sep 2026:\n  - *Data entry app · Subjects saved on the web*\n  - *Data entry app · Enrolments saved on the web*\n  - *Data entry app · Visits saved on the web*\n  - *Media · Images opened on the web*\n  - *Voids · Records voided on the web*"),
     ("top_used", 9, 0, 12, 9, [m(pm, "top_used", "measure"),
                                 m(pmo, "top_used", "months"), m(pt, "top_used", "top")]),
     ("top_setup", 9, 12, 12, 9, [m(ps, "top_setup", "setup_feature")])])

po = param("organisation", "Organisation", values=org_names, default="Goonj")
pf2 = param("feature", "Feature", values=features_used, default="Data entry app")
pmo2 = param("months", "Months", "number/=", default=12)
D["org"] = dashboard("Feature usage: organisation detail",
    "One organisation: its use of a feature month by month, and everything it has set up.",
    [po, pf2, pmo2],
    [text(0, 0, 24, 9, "**Work in progress**\n\n### How to use\n- Pick an **Organisation**, a **Feature** and how many **Months**\n- Months are full months; the current month is left out\n- The chart shows each of the feature's measures month by month; months with no use show no point\n- The table on the right lists everything the organisation has set up\n- How current each number is, and how far back it goes: see the table at the top of *Feature usage: summary*\n- These five measures come from the web firewall log, so they start on 5 Sep 2026:\n  - *Data entry app · Subjects saved on the web*\n  - *Data entry app · Enrolments saved on the web*\n  - *Data entry app · Visits saved on the web*\n  - *Media · Images opened on the web*\n  - *Voids · Records voided on the web*"),
     ("org_monthly", 9, 0, 16, 9, [m(po, "org_monthly", "organisation"), m(pf2, "org_monthly", "feature"), m(pmo2, "org_monthly", "months")]),
     ("org_setup", 9, 16, 8, 9, [m(po, "org_setup", "organisation")])])

json.dump({**st, "dashboards": D}, open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "state.json"), "w"))
for k, d in D.items():
    print(k, f"https://reporting.avniproject.org/dashboard/{d}")
