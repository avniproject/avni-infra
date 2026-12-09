# ---------------------------------------------------------------------------
# /etl on the public hostname, as production
#
# avni-webapp calls ETL on its own origin (EtlJobService: /etl/job...), and production's nginx
# strips the prefix and proxies to avni-etl (nginx_appserver: location /etl/). Here the load
# balancer sends /etl/* to a host nginx on the ETL host, which does the same stripping -- the
# load balancer cannot rewrite paths, and avni-etl unchanged keeps /ping unauthenticated for the
# health check.
#
# Off unless etl_route_port is set; the load-test environment has no reason to expose ETL.
# ---------------------------------------------------------------------------

locals {
  etl_route = var.enable_etl && var.etl_route_port != null
}

resource "aws_vpc_security_group_egress_rule" "alb_to_etl" {
  count                        = local.etl_route ? 1 : 0
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.etl.id
  from_port                    = var.etl_route_port
  to_port                      = var.etl_route_port
  ip_protocol                  = "tcp"
  description                  = "ALB to the ETL proxy on the ETL host"
}

resource "aws_vpc_security_group_ingress_rule" "etl_from_alb" {
  count                        = local.etl_route ? 1 : 0
  security_group_id            = aws_security_group.etl.id
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = var.etl_route_port
  to_port                      = var.etl_route_port
  ip_protocol                  = "tcp"
  description                  = "ETL proxy from ALB"
}

resource "aws_lb_target_group" "etl" {
  count    = local.etl_route ? 1 : 0
  name     = "${local.name}-etl"
  port     = var.etl_route_port
  protocol = "HTTP"
  vpc_id   = aws_vpc.this.id

  health_check {
    path                = "/etl/ping"
    protocol            = "HTTP"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
    matcher             = "200"
  }

  tags = { Name = "${local.name}-etl" }
}

resource "aws_lb_target_group_attachment" "etl" {
  count            = local.etl_route ? 1 : 0
  target_group_arn = aws_lb_target_group.etl[0].arn
  target_id        = aws_instance.host["avni-etl"].id
  port             = var.etl_route_port
}

# Below the reporting hosts' rules (100+); host-header rules and this path rule never overlap,
# since /etl is matched on the main hostname only.
resource "aws_lb_listener_rule" "etl" {
  count        = local.etl_route ? 1 : 0
  listener_arn = aws_lb_listener.https.arn
  priority     = 90

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.etl[0].arn
  }

  condition {
    host_header {
      values = [var.zone_name]
    }
  }

  condition {
    path_pattern {
      values = ["/etl/*"]
    }
  }
}
