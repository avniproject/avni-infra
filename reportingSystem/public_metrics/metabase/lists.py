"""Writes lists.json: the feature, measure and set-up feature names the dashboard dropdowns offer.
Run before dash.py when a new feature or measure appears. Names only, through connection 375."""
import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mb import call


def q(sql):
    r = call("POST", "/dataset", {"database": 375, "type": "native", "native": {"query": sql}})
    if r.get("error"):
        raise SystemExit(r["error"])
    return r["data"]["rows"]


used = q("select feature, measure, count(distinct organisation_id) from public_metrics.v_usage_monthly group by 1, 2 order by 1, 2")
setup = q("select feature_group, feature, count(distinct organisation_id) from public_metrics.v_feature_setup group by 1, 2 order by 1, 2")
json.dump({"used": used, "setup": setup}, open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "lists.json"), "w"))
print(f"{len(used)} measures, {len(setup)} set-up features")
