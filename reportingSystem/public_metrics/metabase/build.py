import os, sys, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mb import call
st = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "state.json"))); CID = st["collection"]
lists = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "lists.json")))
DB = 375
features_used = sorted({r[0] for r in lists["used"]})
measures = sorted({r[1] for r in lists["used"]})
setup_features = sorted({r[1] for r in lists["setup"]})
LAST_FULL = "date_trunc('month', current_date - interval '1 month')::date"

def tag(name, display, typ="text", default=None):
    t = {"id": name, "name": name, "display-name": display, "type": typ, "required": default is not None}
    if default is not None:
        t["default"] = default
    return t

def card(name, sql, tags=None, display="table", viz=None, desc=None):
    tags = tags or []
    body = {"name": name, "collection_id": CID, "display": display, "description": desc,
            "dataset_query": {"database": DB, "type": "native",
                              "native": {"query": sql, "template-tags": {t["name"]: t for t in tags}}},
            "visualization_settings": viz or {}}
    existing = [c for c in call("GET", f"/collection/{CID}/items?models=card")["data"] if c["name"] == name]
    if existing:
        call("PUT", f"/card/{existing[0]['id']}", body); return existing[0]["id"]
    return call("POST", "/card", body)["id"]

C = {}
C["setup_summary"] = card("Features set up: organisations per feature", """
select feature_group as "Group", feature as "Feature",
       count(distinct organisation_id) as "Organisations", sum(item_count) as "Items set up"
from public_metrics.v_feature_setup
group by 1, 2 order by 1, 3 desc""", desc="Live organisations that have each feature switched on or configured.")

C["used_summary"] = card("Features used last full month: organisations per measure", f"""
select feature as "Feature", measure as "Measure",
       count(distinct organisation_id) as "Organisations", sum(value) as "Total"
from public_metrics.v_usage_monthly
where month = {LAST_FULL} and value > 0
group by 1, 2 order by 1, 2""", desc="Live organisations that used each feature in the last full calendar month.")

C["dea_vs_phone"] = card("Data entry app against the phone, last 3 full months", """
with x as (
  select organisation_id,
         sum(value) filter (where measure like '%saved on the web') as web,
         sum(value) filter (where measure like '%sent from phones') as phone
  from public_metrics.v_usage_monthly
  where feature = 'Data entry app against the phone'
    and month >= date_trunc('month', current_date - interval '3 months')::date
    and month < date_trunc('month', current_date)::date
  group by 1)
select o.organisation_name as "Organisation", coalesce(web, 0) as "Saved on the web",
       coalesce(phone, 0) as "Sent from phones",
       round(100.0 * coalesce(web, 0) / nullif(coalesce(web, 0) + coalesce(phone, 0), 0), 1) as "Web share %"
from x join public_metrics.v_live_orgs o using (organisation_id)
where coalesce(web, 0) > 0
order by 4 desc, 2 desc""", desc="Subjects, enrolments and visits saved from the web against those sent from phones. Web data starts 5 Sep 2026.")

C["top_used"] = card("Top organisations by use", """
select o.organisation_name as "Organisation",
       case when {{measure}} = 'Files stored' then max(u.value) else sum(u.value) end as "Total"
from public_metrics.v_usage_monthly u join public_metrics.v_live_orgs o using (organisation_id)
where u.feature = {{feature}} and u.measure = {{measure}}
  and u.month >= date_trunc('month', current_date - ({{months}} || ' months')::interval)::date
  and u.month < date_trunc('month', current_date)::date
group by 1 order by 2 desc limit {{top}}""",
    [tag("feature", "Feature", default="Comments"), tag("measure", "Measure", default="Comments written"),
     tag("months", "Months", "number", 3), tag("top", "How many", "number", 5)], display="row",
    desc="Organisations using a feature most over the last full months.")

C["top_setup"] = card("Top organisations by set-up", """
select o.organisation_name as "Organisation", coalesce(s.item_count, 1) as "Items set up"
from public_metrics.v_feature_setup s join public_metrics.v_live_orgs o using (organisation_id)
where s.feature = {{setup_feature}}
order by 2 desc, 1 limit {{top}}""",
    [tag("setup_feature", "Set-up feature", default="Calendars"), tag("top", "How many", "number", 5)], display="row",
    desc="Organisations with the most of a feature set up. On/off settings count as 1.")

C["org_monthly"] = card("Organisation detail: month by month", """
select u.month as "Month", u.measure as "Measure", u.value as "Value"
from public_metrics.v_usage_monthly u join public_metrics.v_live_orgs o using (organisation_id)
where o.organisation_name = {{organisation}} and u.feature = {{feature}}
order by 1""",
    [tag("organisation", "Organisation", default="Goonj"), tag("feature", "Feature", default="Data entry app against the phone")],
    display="line", viz={"graph.dimensions": ["Month", "Measure"], "graph.metrics": ["Value"]},
    desc="One organisation's use of one feature, month by month.")

C["org_setup"] = card("Organisation detail: what it has set up", """
select s.feature_group as "Group", s.feature as "Feature", s.item_count as "Items"
from public_metrics.v_feature_setup s join public_metrics.v_live_orgs o using (organisation_id)
where o.organisation_name = {{organisation}}
order by 1, 2""", [tag("organisation", "Organisation", default="Goonj")])

json.dump({**st, "cards": C}, open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "state.json"), "w"))
print(C)
