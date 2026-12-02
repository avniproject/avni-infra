-- SQLite migration: users at risk (Metabase collection "SQLite migration (team)")
-- Added 2 Dec 2026, alongside the feature usage objects in feature_usage.sql.
--
-- A phone needs free space of at least 1.1 x its Realm database size + 100 MB to make the SQLite
-- copy (measured by the platform team). These views find users below that, from each user's latest
-- sync in the last 60 days.
--
-- Exception to the counts-only rule of public_metrics (decision of 2 Dec 2026, context/decisions-log.md
-- in avni-product-ops): v_sqlite_readiness_users returns staff usernames. It holds no beneficiary
-- data. Only the Administrators-only collection may show it; it must never back a public or shared
-- question.
--
-- Run by a person on the PRODUCTION PRIMARY as openchs:
--   psql -h serverdb.avniproject.org -U openchs -d openchs -f sqlite_readiness.sql
-- Sources (avni-client origin/19.0): app_info.dbSize (MetricsService.js:18-23, bytes, Realm or SQLite
-- file), app_info.activeBackend (SyncTelemetryActions.js:152), device_info.freeDiskStorage (bytes).

begin;

-- One row per user of a live organisation, starting from the users (not from telemetry), so a user
-- with no recent reading shows as 'unknown' instead of vanishing. Status:
--   at risk : latest Realm reading in 60 days has free space < 1.1 x Realm size + 100 MB
--   ok      : latest Realm reading has at least that
--   on SQLite: the user's latest sync in 60 days ran on SQLite (already migrated)
--   unknown : no Realm reading in 60 days (includes users who never sync, e.g. web-only admins)
-- Realm readings only: SQLite phones before 18.3 put the Realm file's size in dbSize.
-- freeDiskStorage is measured at the start of each sync. Both values are bytes.
-- Tables are schema-qualified: some organisations have an old sync_telemetry in their own schema.
create or replace view public_metrics.v_sqlite_readiness_users as
with latest_realm as (
    select distinct on (st.user_id)
           st.user_id,
           st.sync_start_time,
           st.app_version,
           (st.app_info ->> 'dbSize')::numeric / 1048576             as db_mb,
           (st.device_info ->> 'freeDiskStorage')::numeric / 1048576 as free_mb
    from public.sync_telemetry st
    where not st.is_voided
      and st.sync_start_time > now() - interval '60 days'
      and st.sync_start_time < now() + interval '1 day'
      and coalesce(st.app_info ->> 'activeBackend', 'realm') = 'realm'
      and (st.app_info ->> 'dbSize') ~ '^[0-9]+(\.[0-9]+)?$'
      and (st.device_info ->> 'freeDiskStorage') ~ '^-?[0-9]+(\.[0-9]+)?$'
    order by st.user_id, st.sync_start_time desc),
     latest_any as (
    select distinct on (st.user_id)
           st.user_id, coalesce(st.app_info ->> 'activeBackend', 'realm') as backend, st.sync_start_time
    from public.sync_telemetry st
    where not st.is_voided
      and st.sync_start_time > now() - interval '60 days'
      and st.sync_start_time < now() + interval '1 day'
    order by st.user_id, st.sync_start_time desc)
select o.organisation_id,
       o.organisation_name,
       u.username,
       case when a.backend = 'sqlite' then 'on SQLite'
            when r.user_id is null then 'unknown'
            when r.free_mb < 1.1 * r.db_mb + 100 then 'at risk'
            else 'ok' end                                   as status,
       round(r.db_mb, 1)                                    as db_mb,
       round(r.free_mb, 1)                                  as free_mb,
       round(1.1 * r.db_mb + 100, 1)                        as needed_mb,
       round(r.free_mb - (1.1 * r.db_mb + 100), 1)          as headroom_mb,
       r.sync_start_time                                    as reading_date,
       a.sync_start_time                                    as last_sync,
       r.app_version
from public.users u
         join public_metrics.v_live_orgs o on o.organisation_id = u.organisation_id
         left join latest_realm r on r.user_id = u.id
         left join latest_any a on a.user_id = u.id
where not u.is_voided;

-- One row per live organisation: users by status, Realm sizes, and sync health over 60 days.
create or replace view public_metrics.v_sqlite_readiness_orgs as
with r as (select * from public_metrics.v_sqlite_readiness_users),
     syncs as (
         select st.organisation_id::int as organisation_id,
                round(100.0 * count(*) filter (where st.sync_status <> 'complete') / count(*), 1) as fail_pct,
                percentile_cont(0.9) within group (order by extract(epoch from st.sync_end_time - st.sync_start_time))
                    filter (where st.sync_status = 'complete')                                    as p90_sync_s
         from public.sync_telemetry st
         where not st.is_voided
           and st.sync_start_time > now() - interval '60 days'
           and st.sync_start_time < now() + interval '1 day'
         group by 1)
select r.organisation_id,
       r.organisation_name,
       count(*)                                                    as users,
       count(*) filter (where r.status = 'at risk')                as users_at_risk,
       count(*) filter (where r.status = 'ok')                     as users_ok,
       count(*) filter (where r.status = 'on SQLite')              as users_on_sqlite,
       count(*) filter (where r.status = 'unknown')                as users_unknown,
       round((percentile_cont(0.5) within group (order by r.db_mb))::numeric, 1) as median_db_mb,
       max(r.db_mb)                                                as max_db_mb,
       min(r.headroom_mb)                                          as least_headroom_mb,
       s.fail_pct                                                  as sync_fail_pct,
       round(s.p90_sync_s::numeric)                                as p90_sync_seconds
from r
         left join syncs s on s.organisation_id = r.organisation_id
group by r.organisation_id, r.organisation_name, s.fail_pct, s.p90_sync_s;

grant select on public_metrics.v_sqlite_readiness_users, public_metrics.v_sqlite_readiness_orgs
    to avni_metrics_reader;

commit;
