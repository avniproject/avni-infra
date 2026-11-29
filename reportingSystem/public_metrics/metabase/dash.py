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
    p = {"id": slug[:8] + uuid.uuid4().hex[:8], "name": name, "slug": slug, "type": typ,
         "sectionId": "string" if typ.startswith("string") else "number"}
    if values:
        p.update({"values_source_type": "static-list", "values_source_config": {"values": values}, "values_query_type": "list"})
    if default is not None:
        p["default"] = [default]
    return p

def m(p, card, tag):
    return {"parameter_id": p["id"], "card_id": C[card], "target": ["variable", ["template-tag", tag]]}

def dashboard(name, desc, params, cards):
    existing = [d for d in call("GET", f"/collection/{CID}/items?models=dashboard")["data"] if d["name"] == name]
    did = existing[0]["id"] if existing else call("POST", "/dashboard", {"name": name, "description": desc, "collection_id": CID})["id"]
    dashcards = []
    for i, (card, row, col, sx, sy, maps) in enumerate(cards):
        dashcards.append({"id": -(i + 1), "card_id": C[card], "row": row, "col": col, "size_x": sx, "size_y": sy,
                          "parameter_mappings": maps, "visualization_settings": {}})
    call("PUT", f"/dashboard/{did}", {"parameters": params, "dashcards": dashcards, "description": desc})
    return did

D = {}
D["summary"] = dashboard("Feature usage: summary",
    "Which features live organisations have set up, which they used last month, and who leans on the web. avni-product-ops#331.",
    [], [("used_summary", 0, 0, 12, 10, []), ("setup_summary", 0, 12, 12, 10, []), ("dea_vs_phone", 10, 0, 24, 9, [])])

pf = param("feature", "Feature", values=features_used, default="Comments")
pm = param("measure", "Measure", values=measures, default="Comments written")
pmo = param("months", "Months", "number/=", default=3)
pt = param("top", "How many", "number/=", default=5)
ps = param("setup_feature", "Set-up feature", values=setup_features, default="Calendars")
D["top"] = dashboard("Feature usage: top organisations",
    "Pick a feature and measure to see the organisations using it most; pick a set-up feature to see who has the most of it.",
    [pf, pm, pmo, pt, ps],
    [("top_used", 0, 0, 12, 9, [m(pf, "top_used", "feature"), m(pm, "top_used", "measure"),
                                 m(pmo, "top_used", "months"), m(pt, "top_used", "top")]),
     ("top_setup", 0, 12, 12, 9, [m(ps, "top_setup", "setup_feature"), m(pt, "top_setup", "top")])])

po = param("organisation", "Organisation", values=org_names, default="Goonj")
pf2 = param("feature", "Feature", values=features_used, default="Data entry app against the phone")
D["org"] = dashboard("Feature usage: organisation detail",
    "One organisation: its use of a feature month by month, and everything it has set up.",
    [po, pf2],
    [("org_monthly", 0, 0, 16, 9, [m(po, "org_monthly", "organisation"), m(pf2, "org_monthly", "feature")]),
     ("org_setup", 0, 16, 8, 9, [m(po, "org_setup", "organisation")])])

json.dump({**st, "dashboards": D}, open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "state.json"), "w"))
for k, d in D.items():
    print(k, f"https://reporting.avniproject.org/dashboard/{d}")
