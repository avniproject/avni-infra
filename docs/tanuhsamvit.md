# tanuhsamvit runbook

Tanuh's dedicated Avni, at `https://tanuhsamvit.avniproject.org`, in AWS account tanuh-dedicated-saas (458149162631). A fresh install that runs production's builds. Decisions and open questions are in [tanuh-open-questions.md](tanuh-open-questions.md); what runs where for Tanuh is in [tanuh-inventory.md](tanuh-inventory.md).

| Piece | Where | Address |
|---|---|---|
| avni-server, avni-webapp, rules-server | App host, t4g.medium | `tanuhsamvit.avniproject.org` (rules-server is local to the host, port 3000) |
| avni-etl | ETL host, t4g.small, which also runs integration, as production's int-prod does | `tanuhsamvit.avniproject.org/etl` |
| avni-integration-service | ETL host | `integration.tanuhsamvit.avniproject.org` answers only `/lb-health`. Its admin app is not installed yet; see [The integration admin app](#the-integration-admin-app) |
| Tanuh's Superset | Reporting host, t3.medium | `superset.tanuhsamvit.avniproject.org` |
| Tanuh's physician webapp (tanuh-webapp) | App host, beside avni-server; built there from the `tanuh-webapp` repository at production's release, served by nginx on 8080 | `clinician.tanuhsamvit.avniproject.org`, talking only to this installation's Avni |
| Databases `openchs`, `avni_int`, `superset` | RDS `avni-tanuhsamvit`, db.t4g.micro, 20 GB, single-AZ | Private |

Sizes are the smallest that run, to bring everything online and check connectivity (28 Dec 2026), except the app host: it started as a t4g.small (2 GiB) and was grown to a t4g.medium the same day, after the physician webapp's npm build ran it out of memory and the kernel killed avni-server. Size up before Tanuh's users depend on it: the database first (Performance Insights returns from db.t4g.medium), then the other hosts and the Java heaps in `configure/group_vars/tanuhsamvit_vars.yml`.

Infrastructure: `provision/tofu/envs/tanuhsamvit` (OpenTofu, module `avni-env`). Configuration: `configure/tanuhsamvit_*.yml` and `configure/group_vars/tanuhsamvit_vars.yml`, run through the `tanuhsamvit-*` targets in `configure/Makefile`. Every host is private; SSH goes through the EC2 Instance Connect Endpoint (`configure/scripts/eice-ssh-proxy.sh`).

## Credentials

```
aws sso login --profile tanuh-dedicated-saas
eval "$(aws configure export-credentials --profile tanuh-dedicated-saas --format env)"
```

The make targets check the credentials are for 458149162631 and stop otherwise.

## Where secrets live

All in the account, none in the repo:

| Secret | Where |
|---|---|
| Database master password (`openchs`) | Secrets Manager, managed by RDS; `tofu output db_master_secret_arn` |
| Media bucket key (avni-server and ETL use it for S3 and Cognito) | SSM `/avni/tanuhsamvit/media-access-key-id`, `media-secret-access-key`, written by OpenTofu |
| Super-admin `admin`'s Cognito password | SSM `/avni/tanuhsamvit/admin-password` (made by hand, step 15) |
| Superset's database password, secret key and admin password; the integration database password; the default organisation-user database password; upload-user's password | SSM `/avni/tanuhsamvit/*`, created on first use by `configure/scripts/tanuhsamvit-extra-vars.py` and never overwritten |
| avni-server's master keys for organisations' saved model keys and storage credentials | SSM `/avni/tanuhsamvit/model-key-encryption-key`, `storage-credentials-key`, created on first use by the same script. Never rotate: what was saved under them becomes unreadable |
| New Relic licence key | SSM `/avni/tanuhsamvit/newrelic-license-key`, copied by hand from the load test's `/avni/loadtest/newrelic-license-key` (same New Relic account) |
| OpenTofu state | S3 `avni-tofu-state-458149162631`, encrypted with the KMS key `alias/avni-tofu-state` |

`make tanuhsamvit-vars` gathers them into `/tmp/avni-tanuhsamvit-deployables/extra-vars.json`, readable only by you. Delete it when done.

## Builds

The builds are pinned in `configure/tanuhsamvit.mk` (ignored by git; the Makefile's tanuhsamvit section shows the variable names): a commit and the CircleCI artefact URL of each service's build job. On 28 Dec 2026 they were release 18.4, the builds production ran:

| Service | Commit | Build job | Production deploy |
|---|---|---|---|
| avni-server 18.4 | `1632562df` | 28661 | 23 Dec 2026 |
| avni-webapp 18.4 | `926294bc0` | 24225 | 17 Dec 2026 |
| avni-etl 18.4 | `ec2135e64` | 4786 | 23 Dec 2026 |
| rules-server 18.4 | `759debfce` | 2652 | 23 Dec 2026 |
| integration-service | `354dd330b` | 2925 | 7 Dec 2026 |

To find a build: the latest pipeline on the release branch whose production deploy job succeeded, then the artefacts of its build job. integration-service has no release branches: take the `main` build production last deployed, which is often not the latest. The integration admin app is optional (`TSV_INT_WEBAPP_*`); see [The integration admin app](#the-integration-admin-app).

A rebuild from scratch is the [First build](#first-build) below, with a go-ahead for the apply and for each management-account change.

## First build

In order. Steps marked *person* connect to the database or change the management account, and are run by a person, not by an agent.

1. Apply: `cd provision/tofu/envs/tanuhsamvit && tofu plan -out=first.tfplan && tofu apply first.tfplan`.
2. Confirm the alerts subscription: AWS emails avni-infra@samanvayfoundation.org a confirmation link. Nothing is delivered until it is clicked. avni-infra@ is a Google Group that holds mail from outside senders for approval; no-reply@sns.amazonaws.com is now allowed (28 Dec 2026), so the confirmation and the alarms arrive directly. Until the hosts are configured, the load balancer alarms will fire; that is expected.
3. *Person.* Let the reporting host pull Superset's image: add a statement to the management account's ECR repository `avniproject/tanuh-superset` that allows `arn:aws:iam::458149162631:role/avni-tanuhsamvit-instance` (check the name with `tofu state show 'module.avni_env.aws_iam_role.instance'`) `ecr:BatchGetImage`, `ecr:GetDownloadUrlForLayer` and `ecr:BatchCheckLayerAvailability`, as the `VaptPull` statement does for VAPT. Done 28 Dec 2026 as statement `TanuhsamvitPull`.
4. From `configure/`: `make tanuhsamvit-hosts`, then `make tanuhsamvit-ping`. All four hosts should answer.
5. `make tanuhsamvit-publish`: copies the five builds into `s3://avni-tanuhsamvit-458149162631/deployables/`, and the integration admin app's when `TSV_INT_WEBAPP_*` is set.
6. *Person.* `make tanuhsamvit-db-bootstrap`: extensions, avni-server's roles, and the `avni_int` and `superset` databases.
7. `make tanuhsamvit-configure-server`: avni-server's first start runs Flyway, which builds the schema. Wait until `https://tanuhsamvit.avniproject.org` answers.
8. *Person.* `make tanuhsamvit-db-bootstrap` again: the grants on the tables Flyway made.
9. *Person.* `make tanuhsamvit-upload-user`: creates `upload-user`, which the rules server signs in as during CSV uploads. On existing installs it was made by hand; `provision/scripts/upload-user.sh` makes it in the shape of the `admin` user Flyway creates (no organisation, account admin), then the Cognito user with its `custom:userUUID` and the password from SSM `/avni/tanuhsamvit/upload-user-password`. Safe to re-run.
10. `make tanuhsamvit-configure-rules`
11. `make tanuhsamvit-configure-etl`
12. `make tanuhsamvit-configure-integration`
13. `make tanuhsamvit-configure-reporting`: Superset. Its first start upgrades its metadata database; give it a few minutes. On an empty metadata database the first run can fail at `superset db upgrade` with exit 137: two workers race to create the same tables, the container restarts and takes the upgrade with it. Run the target again (28 Dec 2026). If Docker itself fails to start on a new host (`docker.socket` failed, "no sockets found via socket activation"), run `sudo systemctl reset-failed docker.socket docker.service && sudo systemctl start docker.socket docker.service` on the host, then run the target again.
14. `make tanuhsamvit-configure-webapp`: the physician webapp on the app host. Every run builds it there with npm, beside the running avni-server, and the build takes about 1.5 GiB. On 28 Dec 2026 a run on the t4g.small (2 GiB) ran the host out of memory and the kernel killed avni-server (systemd restarted it within two minutes); the app host is a t4g.medium since. Do not shrink the host or grow avni-server's heap without allowing for the build.
15. *Person.* Create the super-admin's sign-in. Flyway creates the Avni user `admin` (users id 1), but not its Cognito user. Its UUID is fixed by `V0_3__CreateOpenCHSUser.sql`: `5fed2907-df3a-4867-aef5-c87f4c78a31a`. Create the Cognito user with that as `custom:userUUID`. Done 28 Dec 2026: email avni-infra@samanvayfoundation.org, password in SSM `/avni/tanuhsamvit/admin-password`.
    ```
    aws cognito-idp admin-create-user --user-pool-id <pool> --username admin \
      --user-attributes Name=custom:userUUID,Value=<uuid> Name=email,Value=<address> Name=email_verified,Value=true \
      --message-action SUPPRESS
    aws cognito-idp admin-set-user-password --user-pool-id <pool> --username admin --password '<password>' --permanent
    ```
    `<pool>` is `tofu output -raw cognito_user_pool_id`. Keep the password in SSM as `/avni/tanuhsamvit/admin-password`.
16. Check: sign in to the webapp as `admin`, create a test organisation (Tanuh's own organisations arrive with the move in open question 5), open Superset at `https://superset.tanuhsamvit.avniproject.org/login/` (user `admin`, password in SSM), open the physician webapp at `https://clinician.tanuhsamvit.avniproject.org`, and check that every alarm is OK in CloudWatch.

## Deploying a new release

Production's builds, so a release here follows a production release. When it follows, and with what approval, is open question 3 in [tanuh-open-questions.md](tanuh-open-questions.md).

1. Update the commits and URLs in `configure/tanuhsamvit.mk` for the services that changed.
2. `make tanuhsamvit-publish`
3. The `tanuhsamvit-configure-*` target for each changed service.

To roll back, set the previous commits in `tanuhsamvit.mk` and run the same targets: the bucket keeps every published build, named by commit. The webapps and the rules server also keep the previous version on the host as `<dir>.old`.

avni-server is a single instance. A deploy restarts it and users see a short outage; pick a quiet time and tell Tanuh.

## The integration admin app

Not installed yet (28 Dec 2026). CircleCI builds it once per environment with that environment's integration address compiled in (`env-templates/*.template` in `integration-admin-app`), so production's build would call production. It needs a build of its own for tanuhsamvit, set as `TSV_INT_WEBAPP_*`; until then publish and configure skip it.

Once installed, the admin app answers only from the ETL host itself, where the service runs, as production's does. To reach it, tunnel to port 6013:

```
ssh -o ProxyCommand="configure/scripts/eice-ssh-proxy.sh %h" -i ~/.ssh/id_ed25519 \
  -L 6013:localhost:6013 ubuntu@<ETL host's instance id>
```

Then open `http://localhost:6013`. `tofu output instance_ids` gives the instance ID.

Every integration's schedule is off. Turning one on means its credentials in SSM, its variables in `group_vars/tanuhsamvit_vars.yml` (copied from production's) and a cron that is not `-`.

## SMS

Cognito sends the invitation (username and temporary password) and verification-code SMS through SNS in ap-south-1, with the IAM role `avni-tanuhsamvit-cognito-sms`.

- The account started in the SMS sandbox with a USD 1 monthly limit: Cognito reports `SmsConfigurationFailure: SNSSandbox` and texts reach only numbers verified in the sandbox. AWS support case 179845554300879 (28 Dec 2026; joya@samanvayfoundation.org on CC) asks for production access, a USD 100 limit and Sender ID AVNISF, as production's case 13015876531 (June 2023) did for the management account.
- India requires DLT registration. The texts are production's approved templates, under Samanvay's DLT entity 1101703670000040651 and Sender ID AVNISF. Cognito cannot pass a DLT entity or template ID, so the text must match a registered template word for word, trailing space included.
- Templates under the brand name TANUH SAMVIT are waiting on DLT approval (Vilpower). The switch is ready, commented in `provision/tofu/envs/tanuhsamvit/main.tf` (`cognito_invite_sms`, `cognito_verification_sms`); once approved, it needs a support case of its own, then an apply.

Check: `aws sns get-sms-sandbox-account-status --region ap-south-1`, and `SmsConfigurationFailure` on the user pool (`aws cognito-idp describe-user-pool`).

## Backups and restore

| What | How it is kept | How to restore |
|---|---|---|
| Database | RDS automated backups, 7 days, with point-in-time restore. Deletion protection is on. A final snapshot is taken if the instance is ever destroyed | Restore to a new instance (console or `aws rds restore-db-instance-to-point-in-time`), check it, then point the hosts at it: set the new endpoint and re-run the configure targets |
| Media (photos, extension files) | S3 versioning. An overwritten or deleted object's previous version is kept 90 days. `tofu destroy` refuses a non-empty bucket | Copy the earlier version back, or remove the delete marker |
| Hosts | Not backed up. Each is rebuilt from OpenTofu and Ansible | Replace the instance with `tofu apply -replace`, then re-run its configure target |
| Secrets | SSM and Secrets Manager | |

Try a database restore once, before Tanuh's users depend on this environment.

## Monitoring

Alarms email avni-infra@samanvayfoundation.org (a Google Group; no-reply@sns.amazonaws.com is allowed past its approval queue) through SNS topic `avni-tanuhsamvit-alerts`:

- a load balancer target unhealthy for 5 minutes: app, ETL, integration, Superset, the physician webapp
- avni-server returning more than 20 5xx responses in each of two 5-minute periods
- a host failing its EC2 status checks for 5 minutes
- the database's CPU above 80% for 15 minutes
- the database's free storage below 15%. Storage autoscaling is off by design, so a full volume stops the database
- the monthly budget (USD 300): 80% spent, or 100% forecast

GuardDuty findings and CloudTrail changes in this account reach the same list through the organisation-wide setup in the management account.

New Relic: avni-server reports as `tanuhsamvit-server` and ETL as `tanuhsamvit-etl`, to account 8563864 in New Relic's EU region (one.eu.newrelic.com), named Tanuh Samvit. The load test reports to the same account as `avni-loadtest`. Integration runs without the agent, as production's does. The agent is installed by `configure-server` and `configure-etl`.

Not set up yet: Bugsnag, and shipping application logs to CloudWatch. Logs are on the hosts (`/var/log/avni_server`, `/var/log/avni-etl-service`, the rules server's under pm2).

## Costs

Every resource is tagged `Client=tanuh-dedicated-saas` and `Environment=tanuhsamvit`. This account's costs are kept out of Tanuh's pass-through bill (`billing/tanuh_cost_report.py`), which selects `Client=tanuh`.
