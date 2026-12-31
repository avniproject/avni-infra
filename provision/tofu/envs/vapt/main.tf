# ---------------------------------------------------------------------------
# VAPT environment
#
# A production-like Avni for a third party's vulnerability assessment and penetration test, in the
# load-test account (936573213727) beside the load-test environment, with its own VPC. Requested
# 9 Dec 2026; expected to run about a month and then be destroyed.
#
# What it simulates is production *from the outside*: public on 443 (80 redirects), the same WAF rate
# rule, avni-server serving avni-webapp, Cognito sign-in, and Metabase, Tanuh's Superset and
# tanuh-webapp at their own hostnames. Versions match production. What it does not simulate is
# production's size or data: small burstable instances, no data until someone creates it, and the
# data-quality service (DQS) behind tanuh-webapp is left unconnected.
#
# Before the first apply:
#   AVNI_ENVIRONMENT=vapt provision/scripts/bootstrap-env-bucket.sh
#   AVNI_ZONE_NAME=vapt.avniproject.org provision/scripts/bootstrap-dns-zone.sh
#   ...then delegate vapt.avniproject.org from avniproject.org in the PRODUCTION account (NS records),
#   or the certificate cannot validate.
# ---------------------------------------------------------------------------

module "avni_env" {
  source = "../../modules/avni-env"

  environment = "vapt"
  zone_name   = "vapt.avniproject.org"
  # Distinct from load-test's 10.60.0.0/16. Nothing peers, so this is for clarity, not necessity.
  vpc_cidr = "10.61.0.0/16"

  # Production-like from outside: open on 443, 80 redirected, WAF rate rule as production.
  public_access = true

  # Production's edge, as read from prod-openchs-load-balancer and reporting-alb on 9 Dec 2026:
  # its TLS policy, its WAF rules and IP sets (waf/, from avni-prod-web-acl; Metabase host
  # matches mapped to this environment's names), the x-ray block, and access logs.
  #
  # One load balancer, not production's two (decided 9 Dec 2026). What that leaves different:
  # port 80 redirects to 443 for every hostname, where production's main load balancer does not
  # listen on 80 at all; and an unknown host reaches avni-server, as on production's main load
  # balancer, rather than reporting-alb's plain 404.
  alb_ssl_policy     = "ELBSecurityPolicy-2016-08"
  waf_rules_template = file("${path.module}/waf/rules.json.tftpl")
  waf_ip_sets        = jsondecode(file("${path.module}/waf/ip-sets.json"))
  alb_access_logs    = true

  # Small and burstable: no meaningful load is expected, only enough to run the services.
  #   avni-server  t4g.small  (2 vCPU, 2 GiB) -- the JVM plus the served webapp; enough for a test
  #                with no real load. The JVM heap is set to fit in the Ansible vars, not left at
  #                production's size.
  #   avni-etl     t4g.small  (2 vCPU, 2 GiB) -- builds the reporting schemas Metabase and Superset read
  #   reporting    t3.large   (2 vCPU, 8 GiB) -- Metabase and Superset in Docker, tanuh-webapp's nginx
  #   database     db.t4g.medium (2 vCPU, 4 GiB) -- the smallest burstable class with Performance
  #                Insights, which the module turns on; micro and small do not support it
  app_instance_class = "t4g.small"
  app_instance_count = 1
  enable_etl         = true
  etl_instance_class = "t4g.small"
  # avni-webapp reaches ETL at /etl on its own origin; nginx on the ETL host strips the prefix.
  etl_route_port = 8080

  enable_reporting_host = true
  # x86: Tanuh's Superset image is published for linux/amd64 only. t3, as production's Tanuh host.
  reporting_architecture   = "amd64"
  reporting_instance_class = "t3.large"
  reporting_hostnames = {
    tanuh    = 8080 # tanuh-webapp, host nginx (production's port for it)
    metabase = 3000 # metabase/metabase in Docker
    superset = 8088 # Tanuh's Superset image in Docker
  }
  db_instance_class    = "db.t4g.medium"
  db_allocated_storage = 50
  # Production runs 16.8 on the primary and 16.13 elsewhere; RDS no longer creates 16.8 (nor the
  # module default, 16.9), so 16.13.
  db_engine_version = "16.13"

  # No load test here.
  enable_injector = false

  # Sign-in as production: Cognito, with the SRP flow avni-client and avni-webapp use.
  enable_cognito = true
  # As production's openchs client.
  cognito_explicit_auth_flows = ["ALLOW_CUSTOM_AUTH", "ALLOW_REFRESH_TOKEN_AUTH", "ALLOW_USER_PASSWORD_AUTH", "ALLOW_USER_SRP_AUTH"]

  # tanuh-webapp uploads mammograms and reports to the media bucket, and reads them back, straight
  # from the browser.
  media_cors_rules = [{
    id              = "tanuh-webapp"
    allowed_origins = ["https://tanuh.vapt.avniproject.org"]
    allowed_methods = ["GET", "PUT"]
    allowed_headers = ["content-type"]
    max_age_seconds = 3000
  }]

  # Tanuh's Superset image lives in the production account's ECR. Its repository policy must also
  # allow this account to pull (a change in the production account).
  ecr_pull_repository_arns = ["arn:aws:ecr:ap-south-1:118388513628:repository/avniproject/tanuh-superset"]

  # Paused between test windows (stopped 17 Dec 2026), so AWS's seven-day restart can arise. Stop it
  # again automatically (db-autostop.tf); a deliberate start is not affected.
  enable_db_autostop = true

  monthly_budget_usd = 400
}
