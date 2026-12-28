# ---------------------------------------------------------------------------
# tanuhsamvit: the dedicated Avni installation for Tanuh
#
# Account tanuh-dedicated-saas (458149162631), at https://tanuhsamvit.avniproject.org. Decided on
# 25 Dec 2026 (docs/tanuh-open-questions.md): a fresh install, not a move of Tanuh's organisations
# off shared production; Tanuh's Superset and no Metabase; small to start, scaled up before go-live;
# the same builds as production. What runs where is in docs/tanuh-inventory.md.
#
# Services and hosts:
#   avni-server + avni-webapp, rules-server   app host            https://tanuhsamvit.avniproject.org
#   avni-etl                                  ETL host            /etl on the same name
#   avni-integration-service                  ETL host, as prod   https://integration.tanuhsamvit.avniproject.org
#   Tanuh's Superset                          reporting host      https://superset.tanuhsamvit.avniproject.org
#   Tanuh's physician webapp (tanuh-webapp)   app host            https://clinician.tanuhsamvit.avniproject.org
#   Postgres 16                               RDS
#
# Made once, before the first apply, and kept when the environment is destroyed:
#   AVNI_AWS_PROFILE=tanuh-dedicated-saas AVNI_ENVIRONMENT=dedicated-saas provision/scripts/bootstrap-state-backend.sh
#   AVNI_AWS_PROFILE=tanuh-dedicated-saas AVNI_EXPECT_ACCOUNT=458149162631 \
#     AVNI_ZONE_NAME=tanuhsamvit.avniproject.org provision/scripts/bootstrap-dns-zone.sh
#   AVNI_AWS_PROFILE=tanuh-dedicated-saas AVNI_EXPECT_ACCOUNT=458149162631 \
#     AVNI_ENVIRONMENT=tanuhsamvit provision/scripts/bootstrap-env-bucket.sh
#   ...and the NS delegation of tanuhsamvit.avniproject.org in avniproject.org (management account).
# All four were done on 25 Dec 2026.
#
# After the first apply: let this environment's instance role pull avniproject/tanuh-superset from
# the management account's ECR (a statement in that repository's policy, as for VAPT).
# ---------------------------------------------------------------------------

module "avni_env" {
  source = "../../modules/avni-env"

  environment = "tanuhsamvit"
  zone_name   = "tanuhsamvit.avniproject.org"
  # Distinct from load-test (10.60) and VAPT (10.61). Nothing peers today; distinct ranges keep
  # that possible.
  vpc_cidr = "10.62.0.0/16"

  # Public on 443, 80 redirected, as production.
  public_access = true

  # Production's WAF rules, as VAPT copied them from avni-prod-web-acl on 9 Dec 2026, with VAPT's
  # host names changed to this zone's. The Metabase rules match nothing here, since this
  # environment runs no Metabase; they are kept so the file stays comparable with VAPT's.
  waf_rules_template = file("${path.module}/waf/rules.json.tftpl")
  waf_ip_sets        = jsondecode(file("${path.module}/waf/ip-sets.json"))
  alb_access_logs    = true

  # Smallest that runs, to bring everything online and check connectivity (decided 28 Dec 2026);
  # sized up before real use. 25 Dec plan in brackets.
  #   avni-server  t4g.medium (2 vCPU, 4 GiB) -- the JVM, the served webapp and the
  #                rules server (Node, under pm2) on one host, as production runs them, and the
  #                physician webapp (nginx; built on the host with npm, which needs memory). Was
  #                t4g.small until 28 Dec 2026, when the webapp's npm build ran it out of memory and
  #                the kernel killed avni-server
  #   avni-etl     t4g.small  (2 vCPU, 2 GiB) [t4g.small] -- ETL and the integration service with
  #                nginx for its admin app, as production's int-prod host runs both (28 Dec 2026).
  #                Two JVMs at 512 MB heap each. Separately they were two t4g.micro
  #   reporting    t3.medium  (2 vCPU, 4 GiB) -- Superset. Unchanged: Superset's first `db upgrade` was killed at
  #                2 GB in VAPT, so a 2 GiB t3.small is too small. x86: the Superset image is
  #                published for linux/amd64 only
  #   database     db.t4g.micro (2 vCPU, 1 GiB) [db.t4g.medium], 20 GB [50]. Performance Insights
  #                off: RDS offers it from db.t4g.medium. max_connections resolves to about 80,
  #                enough for idle services. Storage only grows, so it starts at gp3's minimum
  app_instance_class = "t4g.medium"
  app_instance_count = 1
  # Tanuh's physician webapp beside avni-server (decided 28 Dec 2026): nginx on 8080 serving the
  # built app and passing its API calls to this installation's Avni, at clinician.<zone_name>.
  app_hostnames = {
    clinician = 8080
  }

  enable_etl         = true
  etl_instance_class = "t4g.small"
  # avni-webapp reaches ETL at /etl on its own origin; nginx on the ETL host strips the prefix.
  etl_route_port = 8080

  enable_integration      = true
  integration_on_etl_host = true
  # nginx keeps the admin app to the host itself, as production's int_admin_public: false; the
  # load balancer checks a page nginx serves on its own (tanuhsamvit_integration_servers.yml).
  integration_health_path = "/lb-health"

  enable_reporting_host    = true
  reporting_architecture   = "amd64"
  reporting_instance_class = "t3.medium"
  # Tanuh's Superset alone. Production's Superset shares a host with the physician webapp only
  # because of shared hosting; here the webapp is on the app host (app_hostnames).
  reporting_hostnames = {
    superset = 8088 # Tanuh's Superset image in Docker
  }
  # Tanuh's Superset image is in the management account's ECR.
  ecr_pull_repository_arns = ["arn:aws:ecr:ap-south-1:118388513628:repository/avniproject/tanuh-superset"]

  db_instance_class       = "db.t4g.micro"
  db_allocated_storage    = 20
  db_performance_insights = false
  # RDS no longer creates production's 16.8; 16.13, as VAPT.
  db_engine_version = "16.13"
  # Single-AZ to start. Multi-AZ before go-live is part of sizing up.
  db_multi_az = false
  # This environment will hold real data.
  db_deletion_protection   = true
  db_backup_retention_days = 7

  # No load testing here.
  enable_injector = false

  # Sign-in as production: Cognito, with the SRP flow avni-client and avni-webapp use. Email from
  # Cognito's own sender to start: production Cognito sent 4 emails in the 90 days to 25 Dec 2026,
  # well inside its 50 a day. SES (domain verified in this account) is there if that changes.
  enable_cognito              = true
  cognito_explicit_auth_flows = ["ALLOW_CUSTOM_AUTH", "ALLOW_REFRESH_TOKEN_AUTH", "ALLOW_USER_PASSWORD_AUTH", "ALLOW_USER_SRP_AUTH"]
  # SMS text: the module's defaults for now, the templates already approved on DLT for
  # production. The brand name TANUH SAMVIT is waiting on DLT registration (Vilpower); once its
  # templates are approved, switch to them -- the text must match exactly, trailing space included:
  #   cognito_invite_sms       = "Your TANUH SAMVIT username is {username} and temporary password is {####}. "
  #   cognito_verification_sms = "Your TANUH SAMVIT verification code is {####}. "
  # registered as
  #   Your TANUH SAMVIT username is {#alp#} and temporary password is {#alp#}.
  #   Your TANUH SAMVIT verification code is {#num#}.

  # In use all the time; AWS's seven-day restart of a stopped database never arises.
  enable_db_autostop = false

  monthly_budget_usd = 300

  # Operations (docs/tanuhsamvit.md): alarms and budget notices to the same list GuardDuty's
  # findings reach; the subscription needs its confirmation link clicked once after apply.
  alert_email = "avni-infra@samanvayfoundation.org"

  # Tanuh's photos and extension files: an overwrite or delete can be undone for 90 days, and
  # destroy refuses a non-empty bucket.
  media_versioning = true
}
