# ---------------------------------------------------------------------------
# Reporting host: Metabase, Superset and tanuh-webapp behind the same load balancer
#
# Production runs these on a shared host beside avni-server (Metabase and Tanuh's Superset in Docker,
# tanuh-webapp built and served by host nginx). An environment that has to look like production
# from the outside -- the VAPT environment -- needs them reachable at their own hostnames, so each
# entry in reporting_hostnames becomes <name>.<zone_name>: a DNS record, a name on the certificate
# (dns.tf), a target group on the host's port, and a host-header rule on the HTTPS listener.
# Everything else on the listener still goes to avni-server, which also serves avni-webapp.
#
# Off unless enable_reporting_host is set; the load-test environment does not have one.
# ---------------------------------------------------------------------------

locals {
  reporting_sg = var.enable_reporting_host ? { reporting = aws_security_group.reporting[0].id } : {}
  # Hostnames only exist where the host does.
  reporting_routes = var.enable_reporting_host ? var.reporting_hostnames : {}
  # Listener-rule priorities, stable per name: sorted so adding a name later does not renumber the rest
  # unless it sorts before them.
  reporting_names = sort(keys(local.reporting_routes))

  # Production serves reporting from its own load balancer (reporting-alb); reporting_separate_alb
  # does the same here. Otherwise the hostnames ride on the main load balancer.
  reporting_alb          = var.enable_reporting_host && var.reporting_separate_alb
  reporting_lb_sg_id     = local.reporting_alb ? aws_security_group.reporting_alb[0].id : aws_security_group.alb.id
  reporting_listener_arn = local.reporting_alb ? aws_lb_listener.reporting_https[0].arn : aws_lb_listener.https.arn
  reporting_lb_dns_name  = local.reporting_alb ? aws_lb.reporting[0].dns_name : aws_lb.this.dns_name
  reporting_lb_zone_id   = local.reporting_alb ? aws_lb.reporting[0].zone_id : aws_lb.this.zone_id
}

resource "aws_security_group" "reporting" {
  count       = var.enable_reporting_host ? 1 : 0
  name        = "${local.name}-reporting"
  description = "Reporting host (Metabase, Superset, tanuh-webapp). Reached only from the ALB and the Instance Connect Endpoint."
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${local.name}-reporting" }
}

# One rule per distinct port in each direction, ALB to reporting host only.
resource "aws_vpc_security_group_egress_rule" "alb_to_reporting" {
  for_each                     = toset([for p in values(local.reporting_routes) : tostring(p)])
  security_group_id            = local.reporting_lb_sg_id
  referenced_security_group_id = aws_security_group.reporting[0].id
  from_port                    = tonumber(each.value)
  to_port                      = tonumber(each.value)
  ip_protocol                  = "tcp"
  description                  = "ALB to reporting host :${each.value}"
}

resource "aws_vpc_security_group_ingress_rule" "reporting_from_alb" {
  for_each                     = toset([for p in values(local.reporting_routes) : tostring(p)])
  security_group_id            = aws_security_group.reporting[0].id
  referenced_security_group_id = local.reporting_lb_sg_id
  from_port                    = tonumber(each.value)
  to_port                      = tonumber(each.value)
  ip_protocol                  = "tcp"
  description                  = "Reporting host :${each.value} from ALB"
}

resource "aws_lb_target_group" "reporting" {
  for_each = local.reporting_routes
  name     = "${local.name}-${each.key}"
  port     = each.value
  protocol = "HTTP"
  vpc_id   = aws_vpc.this.id

  # "/" with any 2xx or 3xx: Superset redirects to its login page, Metabase and the tanuh-webapp
  # nginx answer 200. A finer check per app is not worth a per-app path variable.
  health_check {
    path                = "/"
    protocol            = "HTTP"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
    matcher             = "200-399"
  }

  tags = { Name = "${local.name}-${each.key}" }
}

resource "aws_lb_target_group_attachment" "reporting" {
  for_each         = local.reporting_routes
  target_group_arn = aws_lb_target_group.reporting[each.key].arn
  target_id        = aws_instance.host["reporting"].id
  port             = each.value
}

resource "aws_lb_listener_rule" "reporting" {
  for_each     = local.reporting_routes
  listener_arn = local.reporting_listener_arn
  priority     = 100 + index(local.reporting_names, each.key)

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.reporting[each.key].arn
  }

  condition {
    host_header {
      values = ["${each.key}.${var.zone_name}"]
    }
  }
}

resource "aws_route53_record" "reporting" {
  for_each = local.reporting_routes
  zone_id  = data.aws_route53_zone.this.zone_id
  name     = "${each.key}.${var.zone_name}"
  type     = "A"

  alias {
    name                   = local.reporting_lb_dns_name
    zone_id                = local.reporting_lb_zone_id
    evaluate_target_health = false
  }
}

# --- The reporting load balancer, as production's reporting-alb ----------------------------------

resource "aws_security_group" "reporting_alb" {
  count       = local.reporting_alb ? 1 : 0
  name        = "${local.name}-reporting-alb"
  description = "Reporting load balancer: 80 and 443 from anywhere, as production reporting-alb-sg"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${local.name}-reporting-alb" }
}

resource "aws_vpc_security_group_ingress_rule" "reporting_alb_public" {
  for_each          = local.reporting_alb ? toset(["80", "443"]) : toset([])
  security_group_id = aws_security_group.reporting_alb[0].id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = tonumber(each.value)
  to_port           = tonumber(each.value)
  ip_protocol       = "tcp"
  description       = "Public :${each.value}"
}

resource "aws_lb" "reporting" {
  count              = local.reporting_alb ? 1 : 0
  name               = "${local.name}-reporting"
  internal           = false
  load_balancer_type = "application"
  subnets            = aws_subnet.public[*].id
  security_groups    = [aws_security_group.reporting_alb[0].id]
  idle_timeout       = var.alb_idle_timeout

  dynamic "access_logs" {
    for_each = var.alb_access_logs ? [1] : []
    content {
      bucket  = aws_s3_bucket.alb_logs[0].id
      prefix  = "alb/reporting"
      enabled = true
    }
  }

  tags       = { Name = "${local.name}-reporting" }
  depends_on = [aws_s3_bucket_policy.alb_logs]
}

# Unknown hosts get production's plain 404.
resource "aws_lb_listener" "reporting_https" {
  count             = local.reporting_alb ? 1 : 0
  load_balancer_arn = aws_lb.reporting[0].arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = var.alb_ssl_policy
  certificate_arn   = local.certificate_arn

  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "Not found"
      status_code  = "404"
    }
  }
}

resource "aws_lb_listener" "reporting_http" {
  count             = local.reporting_alb ? 1 : 0
  load_balancer_arn = aws_lb.reporting[0].arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"
    redirect {
      protocol    = "HTTPS"
      port        = "443"
      status_code = "HTTP_301"
    }
  }
}

# Production refuses Metabase's automatic dashboards (x-rays) at the edge, ahead of every host rule
# -- on whichever load balancer carries the reporting hostnames.
resource "aws_lb_listener_rule" "reporting_xrays" {
  count        = length(local.reporting_routes) > 0 ? 1 : 0
  listener_arn = local.reporting_listener_arn
  priority     = 5

  action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "X-rays are disabled"
      status_code  = "403"
    }
  }

  condition {
    path_pattern {
      values = ["/api/automagic-dashboards/*", "/api/automagic-dashboards"]
    }
  }
}

# Production puts avni-prod-web-acl on both load balancers.
resource "aws_wafv2_web_acl_association" "reporting" {
  count        = local.reporting_alb ? 1 : 0
  resource_arn = aws_lb.reporting[0].arn
  web_acl_arn  = local.web_acl_arn
}

output "reporting_urls" {
  description = "The reporting host's public URLs, by name."
  value       = { for k, _ in local.reporting_routes : k => "https://${k}.${var.zone_name}" }
}
