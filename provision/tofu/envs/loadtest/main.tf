module "avni_env" {
  source = "../../modules/avni-env"

  environment = "loadtest"

  # Between campaigns the database sits stopped, and AWS restarts it every seven days. Stop it
  # again automatically (db-autostop.tf).
  enable_db_autostop = true

  # The addresses permitted to reach the application port. This is the only
  # input that changes between RUNS rather than between environments, and it is
  # the whole isolation control for that port — the server runs with
  # AVNI_IDP_TYPE=none after the cutover, so anyone who can reach it is
  # whoever they claim to be.
  #
  # Set it per run rather than committing a list here: the office NAT address
  # for a local run, the injector's elastic IP (injector_public_ip output) for
  # an in-VPC one.
  #
  #   tofu -chdir=envs/loadtest apply -var 'injector_allowed_cidrs=["203.0.113.4/32"]'
  #
  # Empty means the port is unreachable, which is the safe default and not an
  # oversight.
  injector_allowed_cidrs = var.injector_allowed_cidrs

  # Normally the module default. Overridden only to park the environment
  # cheaply while idle — see the warning in terraform.tfvars. A measured run
  # must have this back at db.m6g.large.
  db_instance_class = var.db_instance_class
  # Storage performance, through state for the same reason as the classes.
  db_iops               = var.db_iops
  db_storage_throughput = var.db_storage_throughput

  # Module default except during the vertical scale sweep. A resize MUST go
  # through here rather than `aws ec2 modify-instance-attribute`: the CLI route
  # leaves this state believing the host is still m6g.large, and the next apply
  # would silently undo the sweep.
  app_instance_class = var.app_instance_class
  app_instance_count = var.app_instance_count

  # Module default except for plan row 26, which needs an m6g.2xlarge injector.
  # Through state for the reason above.
  injector_instance_class = var.injector_instance_class

  # Empty unless a web app here uploads to S3 directly; see the module variable.
  media_cors_rules = var.media_cors_rules

  # ETL host off: testing under concurrent ETL load is deferred.
  #
  # This is a deliberate deviation, not a saving, and it is worth being precise
  # about what it costs. The module defaults this ON because the harness treats
  # sync-with-concurrent-ETL as a scenario rather than an option: ETL runs a
  # 90-minute Quartz cycle that reads `public` in competition with sync, writes
  # org schemas, and drops and recreates materialised views — all against the
  # same fixed 3,000 IOPS the sync path is contending for. An environment
  # without it is quieter than any real one.
  #
  # So while this is false, results describe sync with the database to itself.
  # That is a real measurement and a useful one; it is just not the number the
  # hosting decision needs, which is the DELTA between the two. Turn it back on
  # and re-run before treating any result as production-representative.
  #
  # The parity report renders ETL as "absent" on every apply while this holds,
  # so the caveat travels with the results rather than living here.
  enable_etl = false

  # Injector off while the environment is only being verified and loaded with
  # data. It is the largest EC2 line at ~USD 148/month and does nothing outside
  # a run: the local injector position drives everything up to and including a
  # smoke test, and the in-VPC one only matters for the quotable runs (#110
  # task 5.4 measured the difference at ~16 ms against ~1.1 ms per request).
  #
  # Re-enabled 2026-10-05 to prepare the first quotable run. Its elastic IP does
  # not survive a rebuild, so this also means enrolling the new address in
  # injector_allowed_cidrs -- the module plans to REMOVE the ALB ingress rule if
  # that variable is ever empty, so the two changes belong in one sitting.
  #
  # Turn it off again between campaigns: it is the largest EC2 line at
  # ~USD 148/month and does nothing outside a run.
  enable_injector = true

  # Everything else takes the module defaults, which encode the decisions in
  # provision/OPENTOFU_LOADTEST_ENV_PLAN.md. Override here only to deviate
  # deliberately — and record the deviation in the parity report.
}
