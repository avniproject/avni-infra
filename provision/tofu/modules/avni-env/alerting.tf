# ---------------------------------------------------------------------------
# Alerting, for an environment that serves real users
#
# Off unless alert_email is set, so the load-test and VAPT environments plan without change.
# When set: an SNS topic that emails alert_email, the existing free-storage alarm and the budget
# report to it, and alarms for what stops users working:
#   - a load balancer target unhealthy (avni-server, ETL, integration, each reporting app)
#   - avni-server answering with 5xx
#   - a host failing its EC2 status checks
#   - the database's CPU pinned
#
# The email subscription waits for its confirmation link to be clicked; until then nothing is
# delivered. docs/tanuhsamvit.md has the step.
# ---------------------------------------------------------------------------

locals {
  alerting      = var.alert_email != null
  alarm_actions = local.alerting ? [aws_sns_topic.alerts[0].arn] : []

  # name -> the target group and load balancer an UnHealthyHostCount alarm watches
  alarmed_target_groups = local.alerting ? merge(
    { app = { tg = aws_lb_target_group.app.arn_suffix, lb = aws_lb.this.arn_suffix } },
    local.etl_route ? { etl = { tg = aws_lb_target_group.etl[0].arn_suffix, lb = aws_lb.this.arn_suffix } } : {},
    var.enable_integration ? { integration = { tg = aws_lb_target_group.integration[0].arn_suffix, lb = aws_lb.this.arn_suffix } } : {},
    { for k, tg in aws_lb_target_group.app_route : "app-${k}" => { tg = tg.arn_suffix, lb = aws_lb.this.arn_suffix } },
    { for k, tg in aws_lb_target_group.reporting : k => {
      tg = tg.arn_suffix
      lb = local.reporting_alb ? aws_lb.reporting[0].arn_suffix : aws_lb.this.arn_suffix
    } },
  ) : {}
}

resource "aws_sns_topic" "alerts" {
  count = local.alerting ? 1 : 0
  name  = "${local.name}-alerts"
  tags  = { Name = "${local.name}-alerts" }
}

# CloudWatch alarms and AWS Budgets both publish here.
resource "aws_sns_topic_policy" "alerts" {
  count = local.alerting ? 1 : 0
  arn   = aws_sns_topic.alerts[0].arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "CloudWatchAlarms"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = aws_sns_topic.alerts[0].arn
        Condition = { StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id } }
      },
      {
        Sid       = "Budgets"
        Effect    = "Allow"
        Principal = { Service = "budgets.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = aws_sns_topic.alerts[0].arn
        Condition = { StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id } }
      },
    ]
  })
}

resource "aws_sns_topic_subscription" "alerts_email" {
  count     = local.alerting ? 1 : 0
  topic_arn = aws_sns_topic.alerts[0].arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_cloudwatch_metric_alarm" "unhealthy_target" {
  for_each = local.alarmed_target_groups

  alarm_name          = "${local.name}-${each.key}-unhealthy"
  alarm_description   = "A ${each.key} target has failed the load balancer's health check for 5 minutes."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "UnHealthyHostCount"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 5
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "breaching"
  dimensions = {
    TargetGroup  = each.value.tg
    LoadBalancer = each.value.lb
  }
  alarm_actions = local.alarm_actions
  ok_actions    = local.alarm_actions
  tags          = { Name = "${local.name}-${each.key}-unhealthy" }
}

resource "aws_cloudwatch_metric_alarm" "app_5xx" {
  count = local.alerting ? 1 : 0

  alarm_name          = "${local.name}-app-5xx"
  alarm_description   = "avni-server answered with more than ${var.alert_5xx_per_5min} 5xx responses in each of two 5-minute periods."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HTTPCode_Target_5XX_Count"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 2
  threshold           = var.alert_5xx_per_5min
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions = {
    TargetGroup  = aws_lb_target_group.app.arn_suffix
    LoadBalancer = aws_lb.this.arn_suffix
  }
  alarm_actions = local.alarm_actions
  ok_actions    = local.alarm_actions
  tags          = { Name = "${local.name}-app-5xx" }
}

resource "aws_cloudwatch_metric_alarm" "host_status" {
  for_each = local.alerting ? aws_instance.host : {}

  alarm_name          = "${local.name}-${each.key}-status-check"
  alarm_description   = "${each.key} has failed its EC2 status checks for 5 minutes."
  namespace           = "AWS/EC2"
  metric_name         = "StatusCheckFailed"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 5
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  dimensions          = { InstanceId = each.value.id }
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
  tags                = { Name = "${local.name}-${each.key}-status-check" }
}

resource "aws_cloudwatch_metric_alarm" "db_cpu" {
  count = local.alerting ? 1 : 0

  alarm_name          = "${local.name}-db-cpu"
  alarm_description   = "The database's CPU has been above 80% for 15 minutes. On a burstable class this also spends CPU credits."
  namespace           = "AWS/RDS"
  metric_name         = "CPUUtilization"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 3
  threshold           = 80
  comparison_operator = "GreaterThanThreshold"
  dimensions          = { DBInstanceIdentifier = aws_db_instance.this.identifier }
  alarm_actions       = local.alarm_actions
  ok_actions          = local.alarm_actions
  tags                = { Name = "${local.name}-db-cpu" }
}
