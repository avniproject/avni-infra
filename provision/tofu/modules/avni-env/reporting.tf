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
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.reporting[0].id
  from_port                    = tonumber(each.value)
  to_port                      = tonumber(each.value)
  ip_protocol                  = "tcp"
  description                  = "ALB to reporting host :${each.value}"
}

resource "aws_vpc_security_group_ingress_rule" "reporting_from_alb" {
  for_each                     = toset([for p in values(local.reporting_routes) : tostring(p)])
  security_group_id            = aws_security_group.reporting[0].id
  referenced_security_group_id = aws_security_group.alb.id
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
  listener_arn = aws_lb_listener.https.arn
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
    name                   = aws_lb.this.dns_name
    zone_id                = aws_lb.this.zone_id
    evaluate_target_health = false
  }
}

output "reporting_urls" {
  description = "The reporting host's public URLs, by name."
  value       = { for k, _ in local.reporting_routes : k => "https://${k}.${var.zone_name}" }
}
