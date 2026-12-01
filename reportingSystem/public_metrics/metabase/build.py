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
select feature_group || ' · ' || feature as "Set-up feature",
       count(distinct organisation_id) as "Organisations", sum(item_count) as "Items set up"
from public_metrics.v_feature_setup
group by feature_group, feature order by feature_group, 2 desc""", desc="Live organisations that have each feature switched on or configured.")

MONTHS = tag("months", "Months", "number", 3)
WINDOW = """month >= date_trunc('month', current_date - ({{months}} || ' months')::interval)::date
  and month < date_trunc('month', current_date)::date"""

C["used_summary"] = card("Features used: organisations per measure", f"""
with w as (select * from public_metrics.v_usage_monthly where {WINDOW} and value > 0)
select feature || ' · ' || measure as "Feature · Measure",
       count(distinct organisation_id) as "Organisations",
       case when measure = 'Files stored'
            then sum(value) filter (where month = (select max(month) from w w2 where w2.measure = 'Files stored'))
            else sum(value) end as "Total"
from w
group by feature, measure order by feature, measure""", [MONTHS],
    desc="Live organisations that used each feature over the last Months full months. Click a row to drill down below.")

C["dea_vs_phone"] = card("Data entry app against the mobile app", """
with x as (
  select organisation_id,
         sum(value) filter (where measure like '%saved on the web') as web,
         sum(value) filter (where measure like '%sent from phones') as phone
  from public_metrics.v_usage_monthly
  where feature in ('Data entry app', 'Mobile app')
    and month >= date_trunc('month', current_date - ({{months}} || ' months')::interval)::date
    and month < date_trunc('month', current_date)::date
  group by 1)
select o.organisation_name as "Organisation", coalesce(web, 0) as "Saved on the web",
       coalesce(phone, 0) as "Sent from phones",
       round(100.0 * coalesce(web, 0) / nullif(coalesce(web, 0) + coalesce(phone, 0), 0), 1) as "Web share %"
from x join public_metrics.v_live_orgs o using (organisation_id)
where coalesce(web, 0) > 0
order by 4 desc, 2 desc""", [MONTHS], desc="Subjects, enrolments and visits saved from the web against those sent from phones, over the last Months full months. Web data starts 5 Sep 2026.")

C["top_used"] = card("Most active organisations: transactional data", """
select o.organisation_name as "Organisation",
       case when max(u.measure) = 'Files stored' then max(u.value) else sum(u.value) end as "Total"
from public_metrics.v_usage_monthly u join public_metrics.v_live_orgs o using (organisation_id)
where u.feature || ' · ' || u.measure = {{measure}}
  and u.month >= date_trunc('month', current_date - ({{months}} || ' months')::interval)::date
  and u.month < date_trunc('month', current_date)::date
group by 1 order by 2 desc limit {{top}}""",
    [tag("measure", "Feature · Measure", default="Comments · Comments written"),
     tag("months", "Months", "number", 3), tag("top", "How many", "number", 5)], display="row",
    desc="Organisations using a feature most over the last full months.")

C["top_setup"] = card("Organisations with this configuration", """
select o.organisation_name as "Organisation", sum(coalesce(s.item_count, 1)) as "Items set up"
from public_metrics.v_feature_setup s join public_metrics.v_live_orgs o using (organisation_id)
where s.feature_group || ' · ' || s.feature = {{setup_feature}}
group by 1 order by 2 desc, 1""",
    [tag("setup_feature", "Set-up feature", default="Cards · Query cards")], display="table",
    desc="Every live organisation that has the feature, most items first. Features that are only switched on or off show 1, meaning switched on.")

C["org_monthly"] = card("Organisation detail: month by month", """
select u.month as "Month", u.measure as "Measure", u.value as "Value"
from public_metrics.v_usage_monthly u join public_metrics.v_live_orgs o using (organisation_id)
where o.organisation_name = {{organisation}} and u.feature = {{feature}}
  and u.month >= date_trunc('month', current_date - ({{months}} || ' months')::interval)::date
  and u.month < date_trunc('month', current_date)::date
order by 1""",
    [tag("organisation", "Organisation", default="Goonj"), tag("feature", "Feature", default="Data entry app"),
     tag("months", "Months", "number", 12)],
    display="line", viz={"graph.dimensions": ["Month", "Measure"], "graph.metrics": ["Value"]},
    desc="One organisation's use of one feature, month by month.")

C["org_setup"] = card("Organisation detail: what it has set up", """
select s.feature_group as "Group", s.feature as "Feature", s.item_count as "Items"
from public_metrics.v_feature_setup s join public_metrics.v_live_orgs o using (organisation_id)
where o.organisation_name = {{organisation}}
order by 1, 2""", [tag("organisation", "Organisation", default="Goonj")])

FM = [tag("measure", "Feature · Measure", default="Comments · Comments written"), MONTHS]

C["trend_measure"] = card("Drill-down: one measure month by month", f"""
select month as "Month", count(distinct organisation_id) as "Organisations",
       sum(value) as "Total"
from public_metrics.v_usage_monthly
where feature || ' · ' || measure = {{{{measure}}}} and {WINDOW} and value > 0
group by 1 order by 1""", FM, display="line",
    viz={"graph.dimensions": ["Month"], "graph.metrics": ["Total", "Organisations"],
         "series_settings": {"Organisations": {"axis": "right", "display": "bar"}}},
    desc="Total use and number of organisations using it, per month.")

TOP_ORGS = f"""
with w as (select * from public_metrics.v_usage_monthly
           where feature || ' · ' || measure = {{{{measure}}}} and {WINDOW}),
     top as (select organisation_id from w group by 1
             order by case when max(measure) = 'Files stored' then max(value) else sum(value) end desc
             limit {{{{top}}}})
select w.month as "Month", o.organisation_name as "Organisation", w.value as "Value"
from w join top using (organisation_id) join public_metrics.v_live_orgs o using (organisation_id)
order by 1, 2"""
FMT = FM + [tag("top", "How many", "number", 5)]
C["trend_orgs"] = card("Drill-down: top organisations month by month", TOP_ORGS, FMT, display="line",
    viz={"graph.dimensions": ["Month", "Organisation"], "graph.metrics": ["Value"]},
    desc="The most active organisations for one measure, one line each.")
C["trend_orgs_table"] = card("Drill-down: top organisations by month (table)", TOP_ORGS, FMT, display="table",
    viz={"table.pivot": True, "table.pivot_column": "Month", "table.cell_column": "Value"},
    desc="The same organisations with exact numbers: one row per organisation, one column per month.")

json.dump({**st, "cards": C}, open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "state.json"), "w"))
print(C)
