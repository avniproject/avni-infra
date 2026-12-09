# ---------------------------------------------------------------------------
# Public access: the load balancer open to the internet, as production's is
#
# The load-test environment admits only injector_allowed_cidrs (security.tf). An environment that
# stands in for production -- the VAPT environment, tested from outside by a third party -- has to
# be reachable the way production is: 443 from anywhere, and 80 redirected to 443. The WAF's
# rate-based rule (loadbalancer.tf) still applies to every source, exactly as in production, so
# scanning from one address will be throttled there too.
#
# Off unless public_access is set.
# ---------------------------------------------------------------------------

resource "aws_vpc_security_group_ingress_rule" "alb_public" {
  # Production's main load balancer listens on 443 only; port 80 is on its reporting-alb. With a
  # separate reporting load balancer the main one here does the same.
  for_each          = var.public_access ? toset(local.reporting_alb ? ["443"] : ["80", "443"]) : toset([])
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = tonumber(each.value)
  to_port           = tonumber(each.value)
  ip_protocol       = "tcp"
  description       = "Public :${each.value}"
}

resource "aws_lb_listener" "http_redirect" {
  count             = var.public_access && !local.reporting_alb ? 1 : 0
  load_balancer_arn = aws_lb.this.arn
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
