# ---------------------------------------------------------------------------
# Integration host (avni-integration-service)
#
# A dedicated installation runs the integration service with nginx in front, serving the
# integration admin app and proxying to the Java service (6013 in group_vars). Ansible configures
# all of that; this file provides the network rules and one public name, integration.<zone_name>,
# on the main load balancer.
#
# The service runs on a host of its own, or, with integration_on_etl_host, on the ETL host, as
# production runs both on int-prod. Sharing, the ETL host carries this file's security group as a
# second one, and the target group points at it.
#
# The load balancer forwards to nginx on integration_port (80 by default): TLS ends at the load
# balancer, as it does for avni-server, so the host needs no certificate of its own and certbot is
# not used. The service keeps its own database, avni_int, on this environment's RDS instance, so the
# host may reach Postgres.
# ---------------------------------------------------------------------------

locals {
  integration_sg       = var.enable_integration ? { integration = aws_security_group.integration[0].id } : {}
  integration_hostname = "integration.${var.zone_name}"
  # The key in compute.tf's hosts map of the host that runs the service.
  integration_host = var.integration_on_etl_host ? "avni-etl" : "integration"
}

resource "aws_security_group" "integration" {
  count       = var.enable_integration ? 1 : 0
  name        = "${local.name}-integration"
  description = "Integration service host (avni-integration-service). Reached only from the ALB and the Instance Connect Endpoint."
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${local.name}-integration" }
}

resource "aws_vpc_security_group_egress_rule" "alb_to_integration" {
  count                        = var.enable_integration ? 1 : 0
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.integration[0].id
  from_port                    = var.integration_port
  to_port                      = var.integration_port
  ip_protocol                  = "tcp"
  description                  = "ALB to nginx on the integration host"
}

resource "aws_vpc_security_group_ingress_rule" "integration_from_alb" {
  count                        = var.enable_integration ? 1 : 0
  security_group_id            = aws_security_group.integration[0].id
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = var.integration_port
  to_port                      = var.integration_port
  ip_protocol                  = "tcp"
  description                  = "Integration nginx from ALB"
}

resource "aws_lb_target_group" "integration" {
  count    = var.enable_integration ? 1 : 0
  name     = "${local.name}-integration"
  port     = var.integration_port
  protocol = "HTTP"
  vpc_id   = aws_vpc.this.id

  health_check {
    path                = var.integration_health_path
    protocol            = "HTTP"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
    matcher             = "200-399"
  }

  tags = { Name = "${local.name}-integration" }
}

resource "aws_lb_target_group_attachment" "integration" {
  count            = var.enable_integration ? 1 : 0
  target_group_arn = aws_lb_target_group.integration[0].arn
  target_id        = aws_instance.host[local.integration_host].id
  port             = var.integration_port
}

# Priority 80: after the x-ray block (5) and before the /etl route (90) and the reporting
# hostnames (100+). Host-header rules do not overlap, so the order only needs to be unique.
resource "aws_lb_listener_rule" "integration" {
  count        = var.enable_integration ? 1 : 0
  listener_arn = aws_lb_listener.https.arn
  priority     = 80

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.integration[0].arn
  }

  condition {
    host_header {
      values = [local.integration_hostname]
    }
  }
}

resource "aws_route53_record" "integration" {
  count   = var.enable_integration ? 1 : 0
  zone_id = data.aws_route53_zone.this.zone_id
  name    = local.integration_hostname
  type    = "A"

  alias {
    name                   = aws_lb.this.dns_name
    zone_id                = aws_lb.this.zone_id
    evaluate_target_health = false
  }
}

output "integration_url" {
  description = "The integration admin app's public URL, or null when the environment has no integration host."
  value       = var.enable_integration ? "https://${local.integration_hostname}" : null
}
