# Tanuh infrastructure: open questions

A running list of questions about Tanuh's infrastructure that are not yet decided. Add a question when it comes up; when one is decided, move it to **Decided** with the date and who decided it. Questions keep their numbers, so a decided one leaves a gap.

The dedicated installation this mostly concerns is in the `tanuh-dedicated-saas` account (458149162631), at `tanuhsamvit.avniproject.org`. What runs where today is in [tanuh-inventory.md](tanuh-inventory.md).

## Open

### 2. How is UAT/staging provided for the SaaS installation?

*Raised 25 Dec 2026.*

This is about a UAT/staging copy of the core Avni services: avni-server with avni-webapp, rules-server, integration and ETL.

**Options:**

| Option | For | Against |
|---|---|---|
| **A separate UAT/staging environment.** A second `avni-env` environment, with its own VPC, database and zone (such as `uat.tanuhsamvit.avniproject.org`), in the same account or another | Releases and infrastructure changes can be tried before they reach production; a fault or heavy test load in UAT cannot touch production data or performance | A second set of hosts, database and load balancer to pay for and keep up to date; two deployments for every release |
| **A tenant on the production SaaS environment.** One or more UAT/staging organisations on the production installation | Nothing extra to run or pay for; UAT sees exactly production's version and configuration | Cannot be used to try a new Avni release or an infrastructure change before production, since both are always on the same version; UAT activity shares production's database and capacity; test and real data sit in one database, separated only by organisation |

**To decide:**
- Which option? The answer depends partly on question 3: a release cycle that tests releases before they go live needs a separate environment.
- If it's a separate environment: in the same account or a separate one?
- If it's a tenant: how UAT organisations are named and kept apart (users, catchments, reporting access), and whether ETL should leave them out.
- The physician webapp's UAT copy (port 8081 on production's Tanuh host): whether the SaaS installation needs one, and where it goes under the option chosen.

### 3. What is the deployment lifecycle for the SaaS environment?

*Raised 25 Dec 2026.*

**The plan so far:** the first install uses the same builds as production. They are pinned in the Makefile and copied into the environment's own bucket, as for VAPT.

**Options:**

| Option | For | Against |
|---|---|---|
| Same day as each Avni release | Tanuh gets fixes at once; one version to support | Tanuh is exposed to a release before it has settled on shared production |
| A week after each Avni release | Production finds the problems first | Two versions in support for a week; hotfixes need their own path |
| Manual approval for each release | Tanuh controls timing, for example around their own UAT | Releases can fall behind and pile up; someone has to own the approval |

**To decide:**
- Which option, or which mix (for example, a week later by default, with manual approval to go live)?
- Who approves: Samanvay, Tanuh or both?
- Do security fixes skip the wait?
- Does a release go to the UAT environment from question 2 first?
- Do Tanuh's own components (Superset image, physician webapp) follow the same cycle, or their own?
- Does deployment stay as `make` targets, or become a CircleCI deploy job with an approval step? The job would use an OIDC role in 458149162631.

### 4. Should the SaaS installation's instances be reserved to reduce cost?

*Raised 28 Dec 2026.*

**Today:** everything in `tanuh-dedicated-saas` is planned on demand: three EC2 hosts and one RDS instance, sized only to check connectivity for now. Commitments trade a lower rate for paying for a fixed amount of capacity for one or three years, used or not.

**Options:**

| Option | For | Against |
|---|---|---|
| Stay on demand | No commitment while sizes and the service layout are still changing | The highest rate |
| Compute Savings Plan (EC2) | Applies across instance families, sizes and Regions, so resizing and Graviton moves keep the discount | Commits to a spend per hour; does not cover RDS |
| EC2 Instance Savings Plan or Reserved Instances | A deeper discount than a Compute Savings Plan | Tied to an instance family in a Region; a family change loses it |
| RDS Reserved Instances | The database is the one host that runs all the time | Tied to engine, class family and deployment (single-AZ or Multi-AZ); going Multi-AZ later changes what is covered |

**To decide:**
- When: after the go-live sizing is settled (the runbook says what is sized up first), not on the connectivity sizes.
- What: EC2 only, RDS only, or both; and how much of the running capacity to commit.
- Term and payment: one or three years; no, partial or all upfront.
- Which account buys: commitments bought in the management account are shared across the organisation by default, so the discount may land on other accounts' usage. Whether to buy in `tanuh-dedicated-saas`, or turn off sharing for it, so the saving shows against this installation.
- How it is billed: this account stays out of Tanuh's pass-through bill (see Decided), so whether, and how, the commitment's cost and saving are reflected in what Tanuh is charged for the dedicated installation.

### 5. How do Tanuh's existing organisations move from shared production to the SaaS installation?

*Raised 28 Dec 2026. To be planned and decided.*

**Today:** Tanuh's organisations, with their users and data, live on Avni's shared production in the management account (118388513628), as do the SAMVIT feed and the Tanuh database link ([tanuh-link.md](tanuh-link.md)). The SaaS installation was decided as a fresh install (see Decided). This question is about moving the existing tenants onto it afterwards.

**To plan:**
- **Scope:** which organisations move (production, UAT, test), and whether all at once or one at a time.
- **Data:** how an organisation's rows are taken out of the shared database and loaded into the new one: Avni's tables, the organisation's database role, its media in S3, and its ETL schema (rebuilt by ETL, or copied).
- **Users and sign-in:** Tanuh's users are in production's Cognito pool. Cognito cannot export passwords, so either every user resets their password, or a migration trigger checks each user against the old pool once at first sign-in. How users are told.
- **Field devices:** data not yet synced to shared production must be synced before the cut-over. How the Android app is pointed at `tanuhsamvit.avniproject.org`.
- **Superset's content and data:** production's dashboards, charts and Superset users, exported or rebuilt; and the reporting data the new Superset reads. Production's Superset reads Tanuh's reporting data through the link in Avni's production VPC ([tanuh-link.md](tanuh-link.md)), which this account cannot reach.
- **Everything else that reads Tanuh's data:** the physician webapp, the SAMVIT feed and the Tanuh database link, DQS and Samiksha in `tanuh-staging` and `tanuh-prod`, and any integration.
- **The cut-over:** a downtime window, a freeze on changes in the old organisations, checks that counts match, and a way back if they do not.
- **Afterwards:** when the organisations are removed from shared production, and what is kept as an archive.
- **Order:** before or after Tanuh goes live on the SaaS installation, and how it fits questions 1 to 3.

**To decide:**
- Whether the organisations move at all, or Tanuh starts fresh on the SaaS installation and shared production keeps the history.
- If they move: when, who signs off on Tanuh's side, and who runs it.

### 6. Does the dedicated installation need Tanuh's Superset?

*Raised 28 Dec 2026 by Dilip (Tanuh). This reopens a decision: Superset is in the services decided on 25 Dec, and its address and image on 28 Dec (see Decided). Those stand until this is answered.*

**Today:** Superset is planned on its own reporting host, a t3.medium, which is the largest host in the installation and runs nothing else. Tanuh already has a Superset on production, at `tanuh-reporting-superset.avniproject.org`. The installation has no Metabase, so without Superset it has no reporting tool.

**Options:**

| Option | For | Against |
|---|---|---|
| Keep it, from the first install | Reporting is there at go-live, on this installation's own data | A host, a database and an image to run and update, with nothing to show until there is data and dashboards |
| Leave it out for now, and add it when it is needed | Saves the host until then; the module already has a switch for it (`enable_reporting_host`) | No reporting in the installation until it is added |
| Leave it out for good | The least to run and pay for | Reports on this installation's data need another tool. Production's Superset is not a substitute: nothing here talks to shared production (see Decided) |

**To decide:**
- Who at Tanuh uses the production Superset today, for which dashboards, and whether they need the same on the dedicated installation.
- Whether that need is there at go-live, or only once the existing organisations move (question 5).
- If it is left out: what Tanuh uses for reports instead.

### 7. Can avni-server run as two instances, for high availability?

*Raised 28 Dec 2026 by Dilip (Tanuh).*

**Today:** one app host runs avni-server, the rules server and the physician webapp. If it fails, all three are down until it is rebuilt, and each avni-server deploy is a short outage ([tanuhsamvit.md](tanuhsamvit.md)).

**Short answer:** the infrastructure can, but avni-server is not yet safe to run as two copies. OpenTofu can add a second host behind the load balancer (`app_instance_count = 2`), but that setting is marked for load tests only. API sign-in is not an obstacle: avni-server keeps no HTTP session, so either copy can serve any request.

**What has to change in avni-server first:**

| What | With two copies |
|---|---|
| Cache (Ehcache, in each server's memory, up to 24 hours) | A change to a cached record, such as a user, concept or catchment, made through one copy can stay stale on the other |
| Timed jobs (message sending, storage management) | Both copies run them, so a message could be sent twice |
| Start-up recovery of bulk uploads | A copy that starts marks uploads updated in the last two hours and still running as failed, and runs them again, even if the other copy is still working on them |
| In-memory locks (user ID prefixes, identifier assignments) | They hold within one copy only, so two requests at once could create overlapping identifiers |

**Planned:** horizontal scaling of avni-server is planned product work, tracked in [avni-product#1946](https://github.com/avniproject/avni-product/issues/1946). It will land over the coming months.

**What has to change in the infrastructure:**
- The module puts every host in the same subnet, so in one Availability Zone. A second host has to go in another zone to survive a zone failure.
- The database is single-AZ. Multi-AZ is planned before go-live; without it the database is still a single point of failure.
- Deploys have to take one host at a time, and database migrations have to work with the old version still running.
- ETL, integration and Superset stay on single hosts.

**Options:**

| Option | For | Against |
|---|---|---|
| One instance, with Multi-AZ RDS and a rehearsed rebuild | No change to avni-server | An outage while a failed host is rebuilt, and a short one at each deploy |
| Two instances, one active and one on standby | Faster recovery than a rebuild; avoids the problems above if only one copy ever runs | A second host to pay for; the switch has to guarantee that the first copy has stopped; still an outage, though shorter |
| Two active instances | Survives the loss of a host or, across zones, of a zone; deploys without an outage | Needs the avni-server changes above, which are product work; a second host to pay for |

**To decide:**
- How much downtime Tanuh accepts, for a failure and for a deploy. This settles whether two instances are needed.
- If they are: active and standby, or both active; and whether before go-live or after.
- Who makes and pays for the avni-server changes, which would benefit shared production too.

## Decided

| Date | Decision | By |
|---|---|---|
| 25 Dec 2026 | The dedicated installation is a fresh install. Tanuh's organisations stay on shared production, and so do the SAMVIT feed and the Tanuh database link (see [tanuh-link.md](tanuh-link.md)). Whether they move later is question 5. | Joy |
| 25 Dec 2026 | Services: avni-server with avni-webapp, rules-server, integration, ETL and Tanuh's Superset. No Metabase. The physician webapp was added on 28 Dec. Whether Superset is needed is question 6. | Joy |
| 25 Dec 2026 | Start small (VAPT-sized hosts) and scale up before go-live. | Joy |
| 25 Dec 2026 | Same builds as production for the first install. | Joy |
| 28 Dec 2026 | Tanuh's Superset and the physician webapp move to the SaaS account. | Joy |
| 28 Dec 2026 | Everything in the SaaS installation talks only to other parts of the SaaS installation: the physician webapp to its Avni, Superset to data in this account. Nothing in it calls shared production. (The Superset image is still pulled from the management account's ECR when the host is configured.) | Joy |
| 28 Dec 2026 | The physician webapp runs on the app host, beside avni-server, at `clinician.tanuhsamvit.avniproject.org` (named `tanuh.` until 28 Dec 2026). It shares production's host with Superset only because of shared hosting. (Was question 1.) | Joy |
| 28 Dec 2026 | No existing DNS name moves to the new setup. `tanuh.avniproject.org` and `tanuh-reporting-superset.avniproject.org` stay where they are; the SaaS installation uses names under `tanuhsamvit.avniproject.org`. | Joy |
| 28 Dec 2026 | Superset: the SaaS installation's Superset is at `superset.tanuhsamvit.avniproject.org`. Its dashboards, charts, users and data move as part of the tenant move (question 5). The image stays in the management account's ECR (`avniproject/tanuh-superset`), pulled across accounts. | Joy |
| 25 Dec 2026 | DQS and the other Tanuh-specific services in `tanuh-staging` and `tanuh-prod` (the SAMVIT dashboard, Samiksha) stay in those accounts. They do not move to the SaaS account. | Joy |
| 25 Dec 2026 | Costs in `tanuh-dedicated-saas` do not flow into Tanuh's monthly pass-through bill. Its resources are tagged `Client=tanuh-dedicated-saas`, never `Client=tanuh`: the bill's variable part reads organisation-wide Cost Explorer data for `Client=tanuh`. | Joy |
