# Tanuh environment inventory

What runs where for Tanuh, by AWS account. Keep it current: when a Tanuh service is added, moved or removed, update its row here in the same change. Open questions and decisions are in [tanuh-open-questions.md](tanuh-open-questions.md).

*Last checked against AWS on 25 Dec 2026* (EC2, RDS, load balancer rules, ECS, ECR, Lambda, DNS; ap-south-1).

## Accounts

| Account | ID | What it is for |
|---|---|---|
| Samanvay Ops (management) | 118388513628 | Avni's shared production, which holds Tanuh's organisations, and Tanuh's physician webapp and Superset |
| tanuh-staging | 234432913930 | Tanuh-specific services, staging |
| tanuh-prod | 733316173552 | Tanuh-specific services, production |
| tanuh-dedicated-saas | 458149162631 | The dedicated Avni installation for Tanuh, `tanuhsamvit.avniproject.org`. Code ready, not applied yet; runbook: [tanuhsamvit.md](tanuhsamvit.md) |
| tanuh-load-vapt-etc | 936573213727 | Avni's load-test and VAPT environments. VAPT includes copies of Tanuh's Superset and physician webapp |

All are in the Tanuh organisational unit, except the management account. CloudTrail (organisation trail) and GuardDuty cover every account.

## Samanvay Ops (management account, 118388513628)

| Service | Where | Address | Managed from |
|---|---|---|---|
| Avni core: server, webapp, rules-server, integration, ETL | Avni's shared production hosts, shared with other organisations | Avni's production addresses | `configure/prod_*` |
| Physician webapp (tanuh-webapp) | `tanuh-physician-app-superset` (i-02a4312ae6e429d68, t3.medium), port 8080, behind `reporting-alb` | `tanuh.avniproject.org` | `configure/prod_tanuh_webapp_servers.yml` |
| Physician webapp, UAT copy (tanuh-webapp-uat) | Same host, port 8081, behind `reporting-alb` (target healthy) | None in practice. The load balancer routes `uat-tanuh.avniproject.org` here, but DNS points that name to `dqs-staging` in tanuh-staging | `configure/prod_tanuh_webapp_servers.yml` |
| Tanuh's Superset | Same host, port 8088, behind `reporting-alb` | `tanuh-reporting-superset.avniproject.org` | `configure/prod_tanuh_superset_servers.yml` |
| Superset image | ECR `avniproject/tanuh-superset` | | |
| Link to Tanuh's databases | Resource endpoints in Avni's prod VPC; Avni's prod ETL writes the SAMVIT feed into `samvit-dashboard-staging` | | By hand: [tanuh-link.md](tanuh-link.md) |

SSH to the Tanuh host: `ssh.tanuh-reporting.avniproject.org`, over Session Manager.

## tanuh-staging (234432913930)

Not managed from this repo.

| Service | Compute | Database | Images | Address |
|---|---|---|---|---|
| DQS (data-quality service) | EC2 `dqs-staging` (i-008c63d6ede398e4e, t3.small) | RDS `dqs` (db.t4g.micro, PostgreSQL) | ECR `dqs/service` | `staging-tanuh.avniproject.org` and `uat-tanuh.avniproject.org` (both A records to 16.4.119.236) |
| SAMVIT dashboard | EC2 `samvit-dashboard-staging` (i-0a6332a60f8f0a13b, t3.small) | RDS `samvit-dashboard-staging` (db.t4g.micro, PostgreSQL); receives the SAMVIT feed from Avni prod | ECR `samvit-dashboard/server` | |
| Samiksha | ECS cluster `samiksha-staging`; Lambda `samiksha-staging-*` (10 functions) | Aurora `samiksha-staging-1` (Serverless, PostgreSQL) | ECR `samiksha/service`, plus model, evaluation and upload repositories | |

## tanuh-prod (733316173552)

Not managed from this repo.

| Service | Compute | Database | Images |
|---|---|---|---|
| Samiksha | ECS cluster `samiksha-prod`; Lambda `samiksha-prod-*` (9 functions) | Aurora `samiksha-prod-1` (Serverless, PostgreSQL) | ECR `samiksha/service`, plus model, evaluation and upload repositories |

No DQS or SAMVIT dashboard here yet.

## tanuh-dedicated-saas (458149162631)

| Item | Status |
|---|---|
| OpenTofu state backend: bucket `avni-tofu-state-458149162631`, KMS key `alias/avni-tofu-state` | Exists |
| DNS zone `tanuhsamvit.avniproject.org` (Z09207471NXL2AW9HY3F8), delegated from `avniproject.org` in the management account | Exists |
| Environment bucket `avni-tanuhsamvit-458149162631`, for builds and artefacts | Exists |
| SES sending domain `tanuhsamvit.avniproject.org` (DKIM verified; SES still in sandbox mode) | Exists |
| Avni core (server with webapp, rules-server, integration, ETL), Tanuh's Superset and the physician webapp | Planned. Superset and the physician webapp are moving here from the management account (decided 28 Dec 2026): the webapp on the app host, Superset on its own. Nothing here talks to shared production, and no existing DNS name moves |

## tanuh-load-vapt-etc (936573213727)

| Environment | Contents | Status |
|---|---|---|
| Load test | Avni core for load testing (`provision/tofu/envs/loadtest`) | Stopped between campaigns |
| VAPT | Production-like Avni for an outside security test, with Tanuh's Superset and physician webapp, at `vapt.avniproject.org` and its subdomains (`provision/tofu/envs/vapt`) | Stopped between test windows; to be destroyed after testing |
