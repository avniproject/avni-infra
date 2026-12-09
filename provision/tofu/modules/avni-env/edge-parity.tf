# ---------------------------------------------------------------------------
# Production's edge, copied: WAF rules and access logs
#
# For the VAPT environment the edge is part of what is tested -- what the WAF blocks, what the
# load balancer answers -- so it has to be production's, not an approximation of it.
#
# WAF: with waf_rules_template set, a second web ACL carries production's rules verbatim
# (envs/vapt/waf/rules.json.tftpl, from get-web-acl on avni-prod-web-acl) and its IP sets
# (ip-sets.json). The module's own ACL, with its single rate rule and the injector exemption,
# stays for the load-test environment, which passes no template.
#
# Access logs: production logs both load balancers to S3; with alb_access_logs set, so does this.
# ---------------------------------------------------------------------------

resource "aws_wafv2_ip_set" "mirror" {
  for_each           = var.waf_rules_template == null ? {} : var.waf_ip_sets
  name               = "${local.name}-${each.key}"
  description        = each.value.description
  scope              = "REGIONAL"
  ip_address_version = each.value.version
  addresses          = each.value.addresses
  tags               = { Name = "${local.name}-${each.key}" }
}

resource "aws_wafv2_web_acl" "mirror" {
  count = var.waf_rules_template == null ? 0 : 1
  name  = "${local.name}-prod-rules"
  scope = "REGIONAL"

  default_action {
    allow {}
  }

  rule_json = templatestring(var.waf_rules_template, {
    ip_sets = { for k, s in aws_wafv2_ip_set.mirror : k => s.arn }
  })

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "${local.name}-prod-rules"
    sampled_requests_enabled   = true
  }

  tags = { Name = "${local.name}-prod-rules" }
}

locals {
  web_acl_arn = var.waf_rules_template == null ? aws_wafv2_web_acl.this.arn : aws_wafv2_web_acl.mirror[0].arn
}

# --- Access logs ---------------------------------------------------------------------------------

data "aws_elb_service_account" "this" {}

resource "aws_s3_bucket" "alb_logs" {
  count         = var.alb_access_logs ? 1 : 0
  bucket        = "${local.name}-alb-logs-${data.aws_caller_identity.current.account_id}"
  force_destroy = true
  tags          = { Name = "${local.name}-alb-logs" }
}

resource "aws_s3_bucket_public_access_block" "alb_logs" {
  count                   = var.alb_access_logs ? 1 : 0
  bucket                  = aws_s3_bucket.alb_logs[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Load balancer logs support SSE-S3 only, not a KMS key.
resource "aws_s3_bucket_server_side_encryption_configuration" "alb_logs" {
  count  = var.alb_access_logs ? 1 : 0
  bucket = aws_s3_bucket.alb_logs[0].id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "alb_logs" {
  count  = var.alb_access_logs ? 1 : 0
  bucket = aws_s3_bucket.alb_logs[0].id
  rule {
    id     = "expire"
    status = "Enabled"
    filter {}
    expiration {
      days = 90
    }
  }
}

# ap-south-1 predates the log-delivery service principal, so its regional ELB account writes.
resource "aws_s3_bucket_policy" "alb_logs" {
  count  = var.alb_access_logs ? 1 : 0
  bucket = aws_s3_bucket.alb_logs[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = data.aws_elb_service_account.this.arn }
      Action    = "s3:PutObject"
      Resource  = "${aws_s3_bucket.alb_logs[0].arn}/alb/*/AWSLogs/${data.aws_caller_identity.current.account_id}/*"
    }]
  })
}
