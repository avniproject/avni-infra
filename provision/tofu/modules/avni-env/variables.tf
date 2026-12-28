# ---------------------------------------------------------------------------
# Identity and networking
# ---------------------------------------------------------------------------

variable "environment" {
  description = "Environment name. Used in resource names and in the Environment tag the Ansible dynamic inventory filters on."
  type        = string
  default     = "loadtest"
}

variable "vpc_cidr" {
  description = "VPC CIDR. Does not need to avoid production's ranges — this environment is in its own account and peers with nothing."
  type        = string
  default     = "10.60.0.0/16"
}

variable "zone_name" {
  description = <<-EOT
    Route53 PUBLIC hosted zone for this environment, delegated from
    avniproject.org.

    This was a private zone until F4 settled on "a security group allowlist,
    not a private subnet" (plan 1.4). A private zone resolves only inside
    associated VPCs, and the customer has asked to run the injector from a
    local machine, so the name has to be publicly resolvable. Access is
    restricted by injector_allowed_cidrs, not by DNS.

    The parent zone lives in the PRODUCTION account, so delegation is a
    one-time manual step there: take this zone's name servers from the
    zone_name_servers output and add them as an NS record set for
    loadtest.avniproject.org in avniproject.org. Nothing here can do it, and
    until it is done the name does not resolve and ACM validation will not
    complete. Do not use avniproject.org itself.
  EOT
  type        = string
  default     = "loadtest.avniproject.org"
}

variable "injector_allowed_cidrs" {
  description = <<-EOT
    Public source addresses permitted to reach the application port. This is
    the whole of the isolation control for that port (plan 1.2): B1 runs the
    server with AVNI_IDP_TYPE=none, so anyone who can reach it is authenticated
    as whoever they claim to be.

    One list, two consumers: the ALB security group ingress and the WAF IP set
    that exempts the injector from the rate-based rule. Two lists that must
    agree will not.

    It changes between RUNS rather than between environments — the office NAT
    address for a local run, the in-VPC injector's elastic IP for a quotable
    one. Enrolling the address is a pre-run step in the harness's G2 checklist;
    a run from an un-enrolled address fails as connection errors that read like
    a server falling over.

    Empty by default, which means the environment is unreachable on the
    application port. That is the safe default, not an oversight.
  EOT
  type        = list(string)
  default     = []

  validation {
    # An open CIDR here would hand an unauthenticated server to the internet.
    condition     = !contains([for c in var.injector_allowed_cidrs : startswith(c, "0.0.0.0/")], true)
    error_message = "An open CIDR defeats the only control on the application port. Enrol specific addresses."
  }
}

# ---------------------------------------------------------------------------
# Compute
#
# Fixed-performance Graviton throughout. Production runs burstable (t3.large,
# db.t4g.large, t3.small) in unlimited mode, so credit exhaustion does not
# throttle it — but a load test is precisely the sustained-CPU workload that
# maximises surplus-credit charges, and a fixed instance removes a variable
# from every run. See the plan, section 5.
# ---------------------------------------------------------------------------

variable "app_instance_class" {
  description = "avni-server host. m6g.large is 2 vCPU / 8 GiB, matching production's t3.large shape at 44% less per hour."
  type        = string
  default     = "m6g.large"
}

variable "app_instance_count" {
  description = <<-EOT
    Number of avni-server hosts behind the load balancer, all of app_instance_class.
    The first keeps the key "avni-server" (so raising the count never replaces it);
    the rest are "avni-server-2" .. "avni-server-N". Every one is tagged
    Role=avni-server, so the Ansible group avniservers holds them all.

    For the load test's scale-out rows only. avni-server is not yet safe to run as
    more than one copy in production (second-level cache, start-up recovery, timed
    jobs, in-memory locks -- see avni-product-ops context/avni-server-horizontal-scaling.md);
    a sync-only load test exercises none of those.
  EOT
  type        = number
  default     = 1
  validation {
    condition     = var.app_instance_count >= 1 && var.app_instance_count <= 8
    error_message = "app_instance_count must be between 1 and 8."
  }
}

variable "enable_etl" {
  description = <<-EOT
    Create the avni-etl host. Defaults ON: the harness requires
    sync-with-concurrent-ETL as a scenario, because ETL runs a 90-minute Quartz
    cycle competing with sync for the same fixed IOPS. The variable exists to
    toggle between runs, not to omit the host.
  EOT
  type        = bool
  default     = true
}

variable "etl_instance_class" {
  description = "avni-etl host. m6g.medium is 1 vCPU / 4 GiB — double production's t3.small memory, which runs a ~1.6 GiB JVM on a 2 GiB box."
  type        = string
  default     = "m6g.medium"
}

variable "enable_injector" {
  description = "Create the Gatling injector inside the VPC. On-demand only — a Spot reclaim mid-run ends the run, and the saving is cents."
  type        = bool
  default     = true
}

variable "injector_instance_class" {
  description = "Load injector. Sized for CPU and network rather than memory. m6g.large carried 10,000 users an hour at ~230 rps on 11-13% CPU."
  type        = string
  default     = "m6g.large"
}

variable "enable_loader" {
  description = "Create the dataset-loader host. Created for the bulk load and destroyed after; not part of steady state."
  type        = bool
  default     = false
}

variable "loader_instance_class" {
  description = "Dataset loader. Runs the generator and its COPY into Postgres."
  type        = string
  default     = "m6g.large"
}

# ---------------------------------------------------------------------------
# Database
# ---------------------------------------------------------------------------

variable "db_instance_class" {
  description = "db.m6g.large keeps production's 2 vCPU / 8 GiB and its Graviton architecture, removing only burstability."
  type        = string
  default     = "db.m6g.large"
}

variable "db_engine_version" {
  description = <<-EOT
    As close to the production primary as AWS still offers.

    Production runs 16.8 and this defaulted to 16.8 to match it. **AWS has
    since withdrawn 16.8 in ap-south-1** — CreateDBInstance fails with
    "Cannot find version 16.8 for postgres" — and the lowest 16.x still
    offered is 16.9. The plan predicted exactly this: 16.8 was always a
    moving target.

    16.9 rather than 16.13, deliberately. The rig should match what production
    IS, not where the rest of the estate has drifted to: the replica,
    prerelease and staging are on 16.13, but sync reads and writes hit the
    PRIMARY, and one minor version away from it is the smallest divergence
    available. Minor releases are bugfix and security work, not planner
    changes, so the practical effect should be nil — but it is a deviation and
    belongs in the parity report as one.

    Revisit when production is upgraded, which its own 16.8 deprecation makes
    a question of when.
  EOT
  type        = string
  default     = "16.9"
}

variable "db_allocated_storage" {
  description = <<-EOT
    Allocated GiB. MUST stay below 400: RDS gp3 for PostgreSQL is a flat
    3000 IOPS / 125 MiB/s across the whole 20-399 GiB band, and at 400 GiB it
    restripes to 12000 / 500 — four times production's storage performance,
    which would mask the very bottleneck this environment exists to find.
    Sized on capacity, not on matching production's 300 GiB: ~70 GB dataset,
    plus a template copy if that reset mechanism wins, plus up to ~62 GB of
    ETL schemas generated during ETL-concurrent runs.
  EOT
  type        = number
  default     = 250

  validation {
    condition     = var.db_allocated_storage >= 20 && var.db_allocated_storage < 400
    error_message = "Must be 20-399 GiB. At 400+ the volume restripes to 12000 IOPS / 500 MiB/s and I/O parity with production is lost."
  }
}

variable "db_multi_az" {
  description = "Production is single-AZ, so this is too. Multi-AZ would add synchronous-standby commit latency production does not have."
  type        = bool
  default     = false
}

variable "public_access" {
  description = <<-EOT
    Open the load balancer to the whole internet on 443, and redirect 80 to 443, as production is.
    Off by default: the load-test environment admits only injector_allowed_cidrs. The WAF rate rule
    still applies to every source, as it does in production.
  EOT
  type        = bool
  default     = false
}

variable "enable_reporting_host" {
  description = "A host for the reporting and companion apps (Metabase, Superset, tanuh-webapp), reached through the load balancer by the hostnames in reporting_hostnames. See reporting.tf."
  type        = bool
  default     = false
}

variable "reporting_instance_class" {
  description = "Instance type of the reporting host."
  type        = string
  default     = "t4g.large"
}

variable "reporting_architecture" {
  description = "CPU architecture of the reporting host: arm64 (Graviton, as every other host) or amd64. amd64 when it runs an image built for x86 only, such as Tanuh's Superset; reporting_instance_class must then be an x86 type."
  type        = string
  default     = "arm64"
  validation {
    condition     = contains(["arm64", "amd64"], var.reporting_architecture)
    error_message = "reporting_architecture must be arm64 or amd64."
  }
}

variable "etl_route_port" {
  description = "When set, /etl/* on the main hostname goes to this port on the ETL host, where a host nginx strips the prefix for avni-etl, as production's nginx does. Null: ETL is not reachable from the load balancer."
  type        = number
  default     = null
}

variable "app_hostnames" {
  description = <<-EOT
    Sub-hostnames of zone_name served from the app host by something other than avni-server, each
    with the port it listens on, e.g. { tanuh = 8080 } gives tanuh.<zone_name> (app-hostnames.tf).
    Each gets a DNS record, a name on the certificate, a target group and a host-header rule.
  EOT
  type        = map(number)
  default     = {}
}

variable "reporting_hostnames" {
  description = <<-EOT
    Sub-hostnames of zone_name served by the reporting host, each with the port it listens on,
    e.g. { metabase = 3000, superset = 8088, tanuh = 8080 } gives metabase.<zone_name> and so on.
    Each gets a DNS record, a name on the certificate, a target group and a host-header rule.
  EOT
  type        = map(number)
  default     = {}
}

variable "ecr_pull_repository_arns" {
  description = "ECR repositories the hosts may pull images from (e.g. the production account's tanuh-superset). The repository's own policy must also allow this account."
  type        = list(string)
  default     = []
}

variable "cognito_explicit_auth_flows" {
  description = "Sign-in flows the Cognito app client allows. avni-client and avni-webapp sign in with amazon-cognito-identity-js's authenticateUser, which uses ALLOW_USER_SRP_AUTH."
  type        = list(string)
  default     = ["ALLOW_ADMIN_USER_PASSWORD_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
}

variable "enable_db_autostop" {
  description = "Stop the database again when AWS restarts it after seven days stopped (db-autostop.tf): an EventBridge rule on RDS-EVENT-0154 and a small Step Functions state machine. For environments that sit stopped between uses."
  type        = bool
  default     = false
}

variable "enable_read_replica" {
  description = "Production has one. Note it is a db.t4g.medium — half the primary's memory — and runs its own parameter group."
  type        = bool
  default     = false
}

variable "replica_instance_class" {
  description = "Read replica. Production's is smaller than its primary; matching that shape matters for read-path fidelity."
  type        = string
  default     = "db.m6g.medium"
}

variable "db_iops" {
  description = "Provisioned IOPS for the gp3 volume; null keeps the 3,000 baseline. Raise for a bulk load, put back after."
  type        = number
  default     = null
}

variable "db_storage_throughput" {
  description = "Provisioned throughput (MB/s) for the gp3 volume; null keeps the 125 MB/s baseline."
  type        = number
  default     = null
}

variable "db_max_connections" {
  description = <<-EOT
    RDS parameter group max_connections, as a STRING so it can carry RDS's own
    expression rather than a constant.

    The default is production's exact value, captured 1 Oct 2026 from
    `openchs-postgres-modified-16`. A constant was 200 here, which is ample for
    the pool (production peaks at 122-130, above the ~100 Tomcat JDBC default
    that caused the July pool exhaustion) but wrong for parity in a way that is
    not about capacity: `work_mem` is allocated per sort per connection, so the
    ceiling sets worst-case memory, and a constant does not track a resize the
    way an expression over instance memory does.

    On a db.m6g.large this resolves to roughly 890.
  EOT
  type        = string
  default     = "LEAST({DBInstanceClassMemory/9531392},5000)"
}

variable "db_log_min_duration_ms" {
  description = "Slow query log threshold. Production's value, captured 1 Oct 2026 from pg_settings — it is set there with ALTER DATABASE, not in the parameter group, so a group comparison does not reveal it."
  type        = number
  default     = 5000
}

variable "db_statement_timeout_ms" {
  description = "Kill a statement after this long. Production's value, captured 1 Oct 2026. 0 disables it, which is what this environment had."
  type        = number
  default     = 7200000
}

variable "db_idle_in_transaction_timeout_ms" {
  description = "Kill a session idle inside a transaction after this long. Production's value; the engine default of 86400000 leaves an abandoned transaction blocking vacuum for a day."
  type        = number
  default     = 3600000
}

variable "db_autovacuum" {
  description = "Leave autovacuum on for realism — production has it on, and an autovacuum storm mid-run is a genuine production failure mode. Record it as a source of run-to-run variance."
  type        = bool
  default     = true
}

variable "restore_from_snapshot" {
  description = "Rebuild from the baseline snapshot rather than an empty instance. The baseline is created and guarded by the harness, and is NOT managed by this module."
  type        = string
  default     = null
}

# ---------------------------------------------------------------------------
# Edge and storage
# ---------------------------------------------------------------------------

variable "alb_idle_timeout" {
  description = "300s, measured on the live prod-openchs-load-balancer. The 400s in provision/server/elb.tf is stale — that is the jasper ALB. Sync requests are long, so this is a real constraint."
  type        = number
  default     = 300
}

variable "waf_rate_limit" {
  description = <<-EOT
    Production's rate-based rule is 550 per 5-minute window per source IP —
    roughly 1.8 req/s, which makes an un-allowlisted load test impossible rather
    than merely degraded. Reproduce the limit, and allowlist the injector's
    subnet ahead of it so every other rule stays in the evaluation path.
  EOT
  type        = number
  default     = 550
}

variable "enable_media_bucket" {
  description = <<-EOT
    Create the media bucket and the IAM user avni-server needs to reach it.
    Defaults ON.

    This was off, on the harness plan's finding that "presigning is local and
    nothing validates the bucket's existence". True for MEDIA and false for
    EXTENSIONS: syncDetails -- the first request of every simulated sync --
    makes a real S3 call to sync extension files, and fails without one.

    It also needs a static access key, which the instance profile cannot
    supply. access.tf prefers an instance profile precisely to avoid long-lived
    keys, but avni-server builds its S3 client with
    AWSStaticCredentialsProvider (AWSS3Service.java) and never consults the
    credential chain, so the profile is invisible to it. Production templates
    IAM user keys onto the box for the same reason; matching that is also
    better parity, because production's S3 calls are real and cost real latency
    on the sync path.

    The key is scoped to this one bucket, in a disposable account, and is
    rotatable.
  EOT
  type        = bool
  default     = true
}

variable "media_cors_rules" {
  description = <<-EOT
    CORS rules for the media bucket, for web apps that read or write media
    straight to S3 with presigned URLs instead of going through avni-server.
    Defaults EMPTY, which means no CORS configuration at all -- what
    production's media bucket had until December 2026, and all the Android
    app, the Data Entry App and the media viewer need: the app is not a
    browser, and the two web apps either upload through avni-server or only
    show signed URLs in <img>/<video> tags, which CORS does not govern.

    A rule grants no access. Every request still needs a presigned URL, which
    only avni-server issues, scoped to the caller's organisation folder. A
    rule only lets a page on a listed origin read S3's response.

    Origins are scheme and host only: "https://uat-tanuh.avniproject.org",
    never "https://uat-tanuh.avniproject.org/". Browsers send the origin
    without a path and S3 matches it exactly, so a trailing slash silently
    matches nothing. Wildcards are refused.

    Do not list localhost origins on a bucket that holds real beneficiary
    media. Local testing belongs on a non-production bucket, or behind a dev
    server proxy that needs no CORS (context/ai-and-data-access.md in
    avni-product-ops).
  EOT
  type = list(object({
    id              = optional(string)
    allowed_origins = list(string)
    allowed_methods = list(string)
    allowed_headers = optional(list(string), [])
    expose_headers  = optional(list(string), [])
    max_age_seconds = optional(number)
  }))
  default = []

  validation {
    condition = alltrue(flatten([
      for rule in var.media_cors_rules : [
        for origin in rule.allowed_origins : can(regex("^https?://[^/*]+$", origin))
      ]
    ]))
    error_message = "Each origin must be scheme and host only, with no path, no trailing slash and no wildcard, e.g. \"https://uat-tanuh.avniproject.org\"."
  }

  validation {
    condition = alltrue(flatten([
      for rule in var.media_cors_rules : [
        for method in rule.allowed_methods : contains(["GET", "PUT", "HEAD", "POST", "DELETE"], method)
      ]
    ]))
    error_message = "allowed_methods may only contain GET, PUT, HEAD, POST and DELETE."
  }
}

variable "enable_cognito" {
  description = <<-EOT
    Create a Cognito pool. Defaults OFF, so the environment starts closed and
    stays closed: B1 (AVNI_IDP_TYPE=none) is decided, and every run uses it.

    B2 — the auth-cost measurement, which is what a pool here would be for — is
    deferred BY CHOICE, and the distinction matters because the earlier reason
    recorded here was wrong. It is not that the simulation lacks a Cognito path:
    AUTH_MODE=cognito is live behind a flag, with its own CognitoHelper, and the
    harness records B2 as available. It is that the measurement can be taken
    whenever it is wanted, and an environment that never passes through an open
    posture is worth more than taking it early.

    To take it: set this true, provision pool users, run the same simulation
    twice with AUTH_MODE=none and AUTH_MODE=cognito, then set it false again.
    It has to run HERE rather than against staging or prerelease — an offset
    measured on a different instance class against a different dataset is not
    the offset this environment's results need adjusting by.

    Until then the recorded position is that server-side latency is understated
    by an unmeasured per-request constant: authenticateByToken is JWT
    verification plus a user lookup, on every request. That belongs in the
    parity report, not in anyone's memory.
  EOT
  type        = bool
  default     = false
}

# ---------------------------------------------------------------------------
# Operations
# ---------------------------------------------------------------------------

variable "log_retention_days" {
  description = "CloudWatch retention. Request logging is high volume — AuthenticationFilter logs twice per request including the query string."
  type        = number
  default     = 14
}

variable "monthly_budget_usd" {
  description = "Budget alarm threshold. Storage dominates: ~250 GiB of gp3 is about USD 33/month whether anything runs or not, against ~USD 6 for the database at 26 hours."
  type        = number
  default     = 150
}

variable "retain_on_destroy" {
  description = "Keep the database's final snapshot on destroy. The baseline snapshot itself lives outside this module and must survive regardless."
  type        = bool
  default     = true
}

variable "ssh_public_key" {
  description = "Public key for the instances. Access is normally via EC2 Instance Connect through the endpoint; this is the break-glass path."
  type        = string
  default     = null
}

variable "ubuntu_release" {
  description = <<-EOT
    Ubuntu release for the hosts, as it appears in Canonical's SSM parameter
    path. 22.04 is conservative — the Ansible roles predate 24.04 and the
    `docker` role still defaults its apt release to focal. Note the Makefile
    passes openjdk-21-jdk explicitly, which 22.04 carries.
  EOT
  type        = string
  default     = "22.04"
}

variable "acm_certificate_arn" {
  description = <<-EOT
    Override with an existing ACM certificate for the ALB's HTTPS listener.
    Null — the default — means the module issues its own, DNS-validated in the
    zone it manages.

    There is no longer a plain-HTTP path. That fallback existed because DNS
    validation was impossible for a private-zone name; the public delegated
    zone of 1.4 removes the obstacle, and production terminates TLS at the ALB,
    so the listener does too. Termination has a measurable per-request cost and
    a rig without it is faster than production for a reason unrelated to the
    code under test.
  EOT
  type        = string
  default     = null
}

variable "waf_managed_rule_groups" {
  description = <<-EOT
    AWS managed rule groups to evaluate alongside the rate-based rule.

    EMPTY BY DEFAULT, deliberately. This defaulted to
    AWSManagedRulesCommonRuleSet, which production does not run and which is a
    live hazard here: its SizeRestrictions_BODY rule blocks request bodies over
    8 KB, and the first request of every simulated sync is a syncDetails POST
    that round-trips the whole status array — one row per entity across roughly
    79 entities — which lands close to that threshold. The push path's
    per-record POSTs are the other candidate. A block reads as a server error
    in the Gatling report, not as a WAF decision.

    A guessed group is worse than none: it costs inspection latency production
    does not pay AND can fail a run. Populate this by transcribing production's
    actual ACL — Block_Known_Spammers and php-rule, whose full statements
    discovery never captured, plus AWSManagedRulesAntiDDoSRuleSet.

    Note the anti-DDoS group probably will not work through this variable as
    written: it takes a managed_rule_group_configs client-side action config
    that the rule loop in loadbalancer.tf does not emit, and it carries a
    standing monthly charge. Verify against the account before assuming this is
    the knob.
  EOT
  type        = list(string)
  default     = []
}

variable "db_secret_rotation_days" {
  description = <<-EOT
    How often RDS rotates the master password it owns. RDS defaults this to 7,
    which breaks avni-server: the password is copied into appserver.conf at
    playbook time, and a rotation invalidates that copy in a way only visible
    once load forces the connection pool to grow. See the comment on
    aws_secretsmanager_secret_rotation.db_master in database.tf.
  EOT
  type        = number
  default     = 365

  validation {
    condition     = var.db_secret_rotation_days >= 30
    error_message = "Anything under 30 days will land mid-campaign; the server holds a copy of this password, not a reference to it."
  }
}

# --- Production edge parity (VAPT) ----------------------------------------------

variable "alb_ssl_policy" {
  description = "TLS policy on the HTTPS listeners. Production's load balancers use ELBSecurityPolicy-2016-08 (TLS 1.0+); an environment standing in for production for a security test must offer the same."
  type        = string
  default     = "ELBSecurityPolicy-TLS13-1-2-2021-06"
}

variable "waf_rules_template" {
  description = "When set, the web ACL's rules: a JSON rule list (WAFv2 API shape, as get-web-acl returns it) with IP set ARNs written as $${ip_sets[\"<name>\"]}, filled from waf_ip_sets. Used to copy production's avni-prod-web-acl verbatim; replaces the module's own rate-limit and managed-group rules."
  type        = string
  default     = null
}

variable "waf_ip_sets" {
  description = "IP sets the rules template refers to, by name, as production's: { name = { version = \"IPV4\", addresses = [...], description = \"...\" } }."
  type = map(object({
    version     = string
    addresses   = list(string)
    description = string
  }))
  default = {}
}

variable "reporting_separate_alb" {
  description = "Serve the reporting hostnames from their own load balancer, as production's reporting-alb does: 80 redirected to 443, 404 for unknown hosts, Metabase x-rays refused. The main load balancer then listens on 443 only, as prod-openchs-load-balancer does."
  type        = bool
  default     = false
}

variable "alb_access_logs" {
  description = "Write the load balancers' access logs to a bucket of their own, as production does."
  type        = bool
  default     = false
}

variable "enable_integration" {
  description = "Run avni-integration-service on a host of its own, at integration.<zone_name> (integration.tf)."
  type        = bool
  default     = false
}

variable "integration_on_etl_host" {
  description = "Run the integration service on the ETL host rather than a host of its own, as production runs both on int-prod. integration_instance_class is then unused; size etl_instance_class for both."
  type        = bool
  default     = false

  validation {
    condition     = !var.integration_on_etl_host || var.enable_etl
    error_message = "integration_on_etl_host needs enable_etl: there is no ETL host to share."
  }
}

variable "integration_instance_class" {
  description = "Instance type for the integration host. Graviton: the service is plain Java."
  type        = string
  default     = "t4g.small"
}

variable "integration_port" {
  description = "Port the load balancer forwards to on the integration host: nginx, which serves the admin app and proxies to the service."
  type        = number
  default     = 80
}

variable "integration_health_path" {
  description = "Path the load balancer checks on the integration host. Where nginx keeps the admin app private, point this at a path nginx answers itself."
  type        = string
  default     = "/"
}

variable "db_deletion_protection" {
  description = "RDS deletion protection. Off by default, for the disposable environments; turn it on for any environment that holds real data. A destroy then fails until it is turned off again."
  type        = bool
  default     = false
}

variable "db_backup_retention_days" {
  description = "Days of RDS automated backups (point-in-time recovery). null leaves the RDS default, as the disposable environments have always had."
  type        = number
  default     = null
}

variable "alert_email" {
  description = "Address that alarms and budget notifications email, through an SNS topic. Null leaves alerting off (alerting.tf); the load-test and VAPT environments leave it so."
  type        = string
  default     = null
}

variable "alert_5xx_per_5min" {
  description = "5xx responses from avni-server in a 5-minute period above which, twice running, the app-5xx alarm fires."
  type        = number
  default     = 20
}

variable "media_versioning" {
  description = "Version the media bucket, so an overwritten or deleted photo or extension file can be restored. Older versions expire after media_noncurrent_days."
  type        = bool
  default     = false
}

variable "media_noncurrent_days" {
  description = "Days an overwritten or deleted media object's older version is kept, with media_versioning."
  type        = number
  default     = 90
}

# SMS text must match the environment's DLT-registered templates word for word (India: TRAI's
# rules require the brand name in the fixed text). Cognito fills {username} and {####}; in the DLT
# template each is a typed variable. On Vilpower: {username} is {#alp#}; {####} is {#num#} in the
# verification SMS (a numeric code) but {#alp#} in the invitation, where it is avni-server's
# temporary password -- the username's first four characters and the phone's last four digits
# (IdpServiceImpl.getDefaultPassword).
variable "cognito_invite_sms" {
  description = "SMS a new user receives with their username and temporary password."
  type        = string
  default     = "Your Avni username is {username} and temporary password is {####}. "
  validation {
    condition     = strcontains(var.cognito_invite_sms, "{username}") && strcontains(var.cognito_invite_sms, "{####}")
    error_message = "The invitation SMS must contain {username} and {####}."
  }
}

variable "cognito_verification_sms" {
  description = "SMS with a verification code."
  type        = string
  default     = "Your Avni verification code is {####}. "
  validation {
    condition     = strcontains(var.cognito_verification_sms, "{####}")
    error_message = "The verification SMS must contain {####}."
  }
}

variable "db_performance_insights" {
  description = "Performance Insights on the main database. RDS offers it from db.t4g.medium up; turn it off to run on a smaller class."
  type        = bool
  default     = true
}
