# ---------------------------------------------------------------------------
# Stop the database again after AWS's seven-day automatic restart
#
# RDS will not stay stopped for more than seven days: it starts the instance itself and leaves it
# running. Between campaigns that is a database billing by the hour until someone notices -- it
# happened on 24 Nov, 2 Dec and 9 Dec 2026, each caught and stopped by hand.
#
# **Only AWS's own restart triggers this.** RDS publishes its events to the account's default
# EventBridge bus without any subscription, and the forced restart carries its own event,
# RDS-EVENT-0154 ("being started due to it exceeding the maximum allowed time being stopped"). A
# start for a run (env-teardown.sh start, a resize, the console) sends only the ordinary start
# events, which this rule does not match -- so it cannot stop a database someone started on purpose.
#
# **Step Functions, not Lambda.** RDS refuses to stop an instance that is still starting, and the
# forced start takes a while (17 minutes on 9 Dec). A Lambda would sit near its 15-minute ceiling;
# a state machine waits between checks for as long as it needs, calls RDS through Step Functions'
# own SDK integrations, and has no code to maintain. It gives up after an hour (TimeoutSeconds),
# so a database stuck in some other state does not leave an execution running for ever.
#
# The one case it does not cover: someone starting a run within the same ~20 minutes as a forced
# restart would see the database stopped under them. Starting it again is the remedy.
# ---------------------------------------------------------------------------

locals {
  db_autostop_name = "${local.name}-db-autostop"
}

resource "aws_cloudwatch_event_rule" "db_forced_start" {
  count       = var.enable_db_autostop ? 1 : 0
  name        = local.db_autostop_name
  description = "AWS restarted ${aws_db_instance.this.identifier} after seven days stopped: stop it again"
  event_pattern = jsonencode({
    source        = ["aws.rds"]
    "detail-type" = ["RDS DB Instance Event"]
    detail = {
      EventID          = ["RDS-EVENT-0154"]
      SourceIdentifier = [aws_db_instance.this.identifier]
    }
  })
}

resource "aws_cloudwatch_event_target" "db_forced_start" {
  count    = var.enable_db_autostop ? 1 : 0
  rule     = aws_cloudwatch_event_rule.db_forced_start[0].name
  arn      = aws_sfn_state_machine.db_autostop[0].arn
  role_arn = aws_iam_role.db_autostop_events[0].arn
}

resource "aws_sfn_state_machine" "db_autostop" {
  count    = var.enable_db_autostop ? 1 : 0
  name     = local.db_autostop_name
  role_arn = aws_iam_role.db_autostop_sfn[0].arn
  definition = jsonencode({
    Comment        = "Wait for ${aws_db_instance.this.identifier} to finish AWS's forced start, then stop it"
    TimeoutSeconds = 3600
    StartAt        = "Describe"
    States = {
      Describe = {
        Type       = "Task"
        Resource   = "arn:aws:states:::aws-sdk:rds:describeDBInstances"
        Parameters = { DbInstanceIdentifier = aws_db_instance.this.identifier }
        ResultSelector = {
          "status.$" = "$.DbInstances[0].DbInstanceStatus"
        }
        ResultPath = "$.db"
        Next       = "Ready"
      }
      Ready = {
        Type = "Choice"
        Choices = [
          { Variable = "$.db.status", StringEquals = "available", Next = "Stop" },
          # Someone stopped it already, or a stop is under way: nothing to do.
          { Variable = "$.db.status", StringEquals = "stopped", Next = "AlreadyStopped" },
          { Variable = "$.db.status", StringEquals = "stopping", Next = "AlreadyStopped" },
        ]
        Default = "Wait"
      }
      Wait = {
        Type    = "Wait"
        Seconds = 60
        Next    = "Describe"
      }
      Stop = {
        Type       = "Task"
        Resource   = "arn:aws:states:::aws-sdk:rds:stopDBInstance"
        Parameters = { DbInstanceIdentifier = aws_db_instance.this.identifier }
        End        = true
      }
      AlreadyStopped = { Type = "Succeed" }
    }
  })
}

# EventBridge may start an execution of this one state machine, and nothing else.
data "aws_iam_policy_document" "db_autostop_events_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "db_autostop_events" {
  count              = var.enable_db_autostop ? 1 : 0
  name               = "${local.db_autostop_name}-events"
  assume_role_policy = data.aws_iam_policy_document.db_autostop_events_assume.json
}

resource "aws_iam_role_policy" "db_autostop_events" {
  count = var.enable_db_autostop ? 1 : 0
  name  = "start-${local.db_autostop_name}"
  role  = aws_iam_role.db_autostop_events[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "states:StartExecution"
      Resource = aws_sfn_state_machine.db_autostop[0].arn
    }]
  })
}

# The state machine may read this one database's state and stop it, and nothing else.
data "aws_iam_policy_document" "db_autostop_sfn_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["states.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "db_autostop_sfn" {
  count              = var.enable_db_autostop ? 1 : 0
  name               = "${local.db_autostop_name}-sfn"
  assume_role_policy = data.aws_iam_policy_document.db_autostop_sfn_assume.json
}

resource "aws_iam_role_policy" "db_autostop_sfn" {
  count = var.enable_db_autostop ? 1 : 0
  name  = "stop-${aws_db_instance.this.identifier}"
  role  = aws_iam_role.db_autostop_sfn[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["rds:DescribeDBInstances", "rds:StopDBInstance"]
      Resource = aws_db_instance.this.arn
    }]
  })
}
