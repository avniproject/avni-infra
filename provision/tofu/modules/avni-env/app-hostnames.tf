# ---------------------------------------------------------------------------
# Extra hostnames on the app host
#
# Each entry in app_hostnames becomes <name>.<zone_name>, served by something on the app host
# other than avni-server on its port: a DNS record, a name on the certificate (dns.tf), a target
# group on that port with every app host in it, and a host-header rule on the HTTPS listener.
# reporting.tf does the same for the reporting host.
#
# A dedicated installation uses it for a web app that sits beside avni-server, such as Tanuh's
# physician webapp: nginx on the app host serving the built app and passing its API calls to Avni.
#
# Empty by default; the load-test and VAPT environments have none.
# ---------------------------------------------------------------------------

locals {
  app_routes = var.app_hostnames
  # Listener-rule priorities, stable per name, after the reporting hostnames (100+).
  app_route_names = sort(keys(local.app_routes))
  # One attachment per hostname and app host.
  app_route_attachments = {
    for pair in setproduct(local.app_route_names, local.app_hosts) :
    "${pair[0]}/${pair[1]}" => { name = pair[0], host = pair[1] }
  }
}

# One rule per distinct port in each direction, main ALB to app hosts only.
resource "aws_vpc_security_group_egress_rule" "alb_to_app_routes" {
  for_each                     = toset([for p in values(local.app_routes) : tostring(p)])
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.app.id
  from_port                    = tonumber(each.value)
  to_port                      = tonumber(each.value)
  ip_protocol                  = "tcp"
  description                  = "ALB to app host :${each.value}"
}

resource "aws_vpc_security_group_ingress_rule" "app_routes_from_alb" {
  for_each                     = toset([for p in values(local.app_routes) : tostring(p)])
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = tonumber(each.value)
  to_port                      = tonumber(each.value)
  ip_protocol                  = "tcp"
  description                  = "App host :${each.value} from ALB"
}

resource "aws_lb_target_group" "app_route" {
  for_each = local.app_routes
  name     = "${local.name}-app-${each.key}"
  port     = each.value
  protocol = "HTTP"
  vpc_id   = aws_vpc.this.id

  # "/" with any 2xx or 3xx, as the reporting hostnames.
  health_check {
    path                = "/"
    protocol            = "HTTP"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
    matcher             = "200-399"
  }

  tags = { Name = "${local.name}-app-${each.key}" }
}

resource "aws_lb_target_group_attachment" "app_route" {
  for_each         = local.app_route_attachments
  target_group_arn = aws_lb_target_group.app_route[each.value.name].arn
  target_id        = aws_instance.host[each.value.host].id
  port             = local.app_routes[each.value.name]
}

resource "aws_lb_listener_rule" "app_route" {
  for_each     = local.app_routes
  listener_arn = aws_lb_listener.https.arn
  priority     = 150 + index(local.app_route_names, each.key)

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app_route[each.key].arn
  }

  condition {
    host_header {
      values = ["${each.key}.${var.zone_name}"]
    }
  }
}

resource "aws_route53_record" "app_route" {
  for_each = local.app_routes
  zone_id  = data.aws_route53_zone.this.zone_id
  name     = "${each.key}.${var.zone_name}"
  type     = "A"

  alias {
    name                   = aws_lb.this.dns_name
    zone_id                = aws_lb.this.zone_id
    evaluate_target_health = false
  }
}

output "app_hostname_urls" {
  description = "URLs of the extra hostnames served from the app host, by name."
  value       = { for k in local.app_route_names : k => "https://${k}.${var.zone_name}" }
}
