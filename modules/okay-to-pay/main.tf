# The scheduled okay-to-pay pass: the API image's own command, run for one domain in its own task.
#
# It has its own task, roles and mail settings, so turning its mail on starts no other email. The
# API keeps its own MAIL_TRANSPORT and TEAMS_TRANSPORT. There are four separate switches:
# mail_enabled and teams_enabled (delivery), schedule_enabled (the clock), and each flow's mode in
# the app. Everything is off by default, and the schedule cannot be enabled until mail is on, the
# handover is verified and someone is subscribed to the alerts.
#
# Two runs at once are safe in the app, not here: EventBridge Scheduler delivers at least once and
# nothing stops a slow run overlapping the next. The app skips an order another run holds and
# commits a delivery claim before it hands over any mail, so a second run cannot send it again.
# A failed launch is never retried; the next pass tries again.

terraform {
  required_version = ">= 1.9"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

data "aws_region" "current" {}
data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  prefix    = "${var.name}-okay-to-pay"
  region    = data.aws_region.current.region
  account   = data.aws_caller_identity.current.account_id
  partition = data.aws_partition.current.partition

  # Without a route, the app writes no cards at all.
  teams_routes = var.teams_enabled && var.teams != null ? {
    TEAMS_TRANSPORT = "post-card"
    TEAMS_CHANNELS  = jsonencode({ (var.domain_id) = { procurement = var.teams.channel } })
    } : {
    TEAMS_TRANSPORT = "disabled"
  }
  common = merge(var.environment, local.teams_routes, {
    AWS_REGION           = local.region
    WEB_URL              = var.web_url
    TEAMS_WORKER_ENABLED = "false"
  })

  jobs = merge({
    send = {
      command = ["python", "-m", "app.send_okay_to_pay", "--domain-id", var.domain_id]
      enabled = var.schedule_enabled
      key_arn = var.mail_enabled && var.mail != null ? var.mail.signing_key_arn : null
      environment = merge(local.common, var.mail_enabled && var.mail != null ? {
        MAIL_TRANSPORT             = "graph"
        MAIL_FROM                  = var.mail.from
        MAIL_WORDMARK              = var.mail.wordmark
        MAIL_WORDMARK_TAGLINE      = var.mail.wordmark_tagline
        MAIL_FOOTER                = var.mail.footer
        GRAPH_TENANT_ID            = var.mail.tenant_id
        GRAPH_CLIENT_ID            = var.mail.client_id
        GRAPH_OIDC_ISSUER_URL      = var.mail.issuer_url
        GRAPH_OIDC_SIGNING_KEY_ARN = var.mail.signing_key_arn
        GRAPH_OIDC_SUBJECT         = var.mail.subject
        } : {
        MAIL_TRANSPORT = "disabled"
      })
    }
    }, var.teams_enabled && var.teams != null ? {
    # Posts what is already in the notification ledger, so it never holds up a pass or its mail.
    cards = {
      command = ["python", "-m", "app.teams_send", "--send", "--limit", "20"]
      enabled = var.schedule_enabled
      key_arn = var.teams.signing_key_arn
      environment = merge(local.common, {
        MAIL_TRANSPORT             = "disabled"
        TEAMS_POST_CARD_URL        = var.teams.post_card_url
        TEAMS_AUDIENCE             = var.teams.audience
        TEAMS_TENANT_ID            = var.teams.tenant_id
        TEAMS_CLIENT_ID            = var.teams.client_id
        TEAMS_OIDC_ISSUER_URL      = var.teams.issuer_url
        TEAMS_OIDC_SIGNING_KEY_ARN = var.teams.signing_key_arn
        TEAMS_OIDC_SUBJECT         = var.teams.subject
      })
    }
  } : {})

  family_arn = {
    for k in keys(local.jobs) :
    k => "arn:${local.partition}:ecs:${local.region}:${local.account}:task-definition/${local.prefix}-${k}"
  }
}

resource "aws_cloudwatch_log_group" "main" {
  name              = "/${var.name}/okay-to-pay"
  retention_in_days = var.log_retention_days
  tags              = var.tags
}

data "aws_iam_policy_document" "tasks_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

# Starts the tasks: pulls the image, writes their log and reads the database URL, and no other
# secret the API has.
resource "aws_iam_role" "execution" {
  name               = "${local.prefix}-execution"
  assume_role_policy = data.aws_iam_policy_document.tasks_assume.json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

data "aws_iam_policy_document" "execution" {
  statement {
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [var.database_url_secret_arn]
  }
  statement {
    actions   = ["kms:Decrypt"]
    resources = [var.kms_key_arn]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["secretsmanager.${local.region}.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "execution" {
  name   = "database-url"
  role   = aws_iam_role.execution.id
  policy = data.aws_iam_policy_document.execution.json
}

# Both roles always exist, because the issuer's key policy names them and KMS refuses a role
# that does not exist yet. Until delivery is on, they can do nothing.
resource "aws_iam_role" "task" {
  for_each           = toset(["send", "cards"])
  name               = "${local.prefix}-${each.key}-task"
  assume_role_policy = data.aws_iam_policy_document.tasks_assume.json
  tags               = var.tags
}

resource "aws_iam_role_policy" "sign" {
  for_each = { for k, job in local.jobs : k => job.key_arn if job.key_arn != null }
  name     = "sign-federation-assertion"
  role     = aws_iam_role.task[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "kms:Sign"
      Resource = each.value
    }]
  })
}

resource "aws_ecs_task_definition" "main" {
  for_each                 = local.jobs
  family                   = "${local.prefix}-${each.key}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.cpu
  memory                   = var.memory
  skip_destroy             = true
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task[each.key].arn
  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = var.cpu_architecture
  }
  container_definitions = jsonencode([{
    name        = each.key
    image       = var.api_image
    essential   = true
    command     = each.value.command
    secrets     = [{ name = "DATABASE_URL", valueFrom = var.database_url_secret_arn }]
    environment = [for k, v in each.value.environment : { name = k, value = v }]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.main.name
        awslogs-region        = local.region
        awslogs-stream-prefix = each.key
      }
    }
  }])
  tags = var.tags
  lifecycle {
    create_before_destroy = true
    precondition {
      condition     = !var.mail_enabled || var.mail != null
      error_message = "mail_enabled needs mail."
    }
    precondition {
      condition     = !var.teams_enabled || var.teams != null
      error_message = "teams_enabled needs teams."
    }
    # Whoever can sign with a key can claim any subject its issuer vouches for.
    precondition {
      condition     = var.mail == null || var.teams == null ? true : var.mail.signing_key_arn != var.teams.signing_key_arn
      error_message = "Mail and Teams need separate issuers and signing keys."
    }
  }
  depends_on = [aws_iam_role_policy_attachment.execution, aws_iam_role_policy.execution]
}

data "aws_iam_policy_document" "scheduler_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account]
    }
  }
}

resource "aws_iam_role" "scheduler" {
  name               = "${local.prefix}-scheduler"
  assume_role_policy = data.aws_iam_policy_document.scheduler_assume.json
  tags               = var.tags
}

data "aws_iam_policy_document" "scheduler" {
  statement {
    actions   = ["ecs:RunTask"]
    resources = [for arn in values(local.family_arn) : "${arn}:*"]
    condition {
      test     = "ArnEquals"
      variable = "ecs:cluster"
      values   = [var.cluster_arn]
    }
  }
  statement {
    actions   = ["iam:PassRole"]
    resources = concat([aws_iam_role.execution.arn], [for k in keys(local.jobs) : aws_iam_role.task[k].arn])
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "scheduler" {
  name   = "run-okay-to-pay"
  role   = aws_iam_role.scheduler.id
  policy = data.aws_iam_policy_document.scheduler.json
}

resource "aws_scheduler_schedule" "main" {
  for_each            = local.jobs
  name                = "${local.prefix}-${each.key}"
  schedule_expression = "rate(${var.interval_minutes} minutes)"
  state               = each.value.enabled ? "ENABLED" : "DISABLED"
  flexible_time_window {
    mode = "OFF"
  }
  target {
    arn      = var.cluster_arn
    role_arn = aws_iam_role.scheduler.arn
    ecs_parameters {
      # By family, known at plan time, so a new revision never makes the target unknown.
      task_definition_arn = local.family_arn[each.key]
      launch_type         = "FARGATE"
      network_configuration {
        subnets          = var.subnet_ids
        security_groups  = [var.security_group_id]
        assign_public_ip = true
      }
    }
    retry_policy {
      maximum_retry_attempts = 0
    }
  }
  lifecycle {
    precondition {
      condition     = !var.schedule_enabled || (var.mail_enabled && var.mail != null)
      error_message = "Enable the schedule only once mail is configured and enabled."
    }
    precondition {
      condition     = !var.schedule_enabled || var.handover_verified
      error_message = "Enable the schedule only once the earlier sender is stopped and its history is imported and checked."
    }
    precondition {
      condition     = !var.schedule_enabled || length(var.alert_subscriptions) > 0
      error_message = "Enable the schedule only with at least one alert subscription."
    }
  }
  depends_on = [aws_ecs_task_definition.main, aws_iam_role_policy.scheduler]
}

# Alerts. Unencrypted, because a CloudWatch alarm cannot publish under the AWS-managed SNS key.
# The messages hold resource names and exit codes, never invoice data.
resource "aws_sns_topic" "alerts" {
  name = "${local.prefix}-alerts"
  tags = var.tags
}

locals {
  alert_sources = {
    cloudwatch = "arn:${local.partition}:cloudwatch:${local.region}:${local.account}:alarm:${local.prefix}-silent"
    events     = "arn:${local.partition}:events:${local.region}:${local.account}:rule/${local.prefix}-failed"
  }
}

data "aws_iam_policy_document" "alerts" {
  dynamic "statement" {
    for_each = local.alert_sources
    content {
      actions   = ["sns:Publish"]
      resources = [aws_sns_topic.alerts.arn]
      principals {
        type        = "Service"
        identifiers = ["${statement.key}.amazonaws.com"]
      }
      condition {
        test     = "ArnEquals"
        variable = "aws:SourceArn"
        values   = [statement.value]
      }
    }
  }
}

resource "aws_sns_topic_policy" "alerts" {
  arn    = aws_sns_topic.alerts.arn
  policy = data.aws_iam_policy_document.alerts.json
}

resource "aws_sns_topic_subscription" "alerts" {
  for_each  = var.alert_subscriptions
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = each.value.protocol
  endpoint  = each.value.endpoint
}

# Every run that fails: a non-zero exit (such as invalid settings), or a task that never started
# or ended with no exit code.
resource "aws_cloudwatch_event_rule" "failed" {
  name        = "${local.prefix}-failed"
  description = "An okay-to-pay task failed or could not start."
  event_pattern = jsonencode({
    source        = ["aws.ecs"]
    "detail-type" = ["ECS Task State Change"]
    detail = {
      clusterArn        = [var.cluster_arn]
      lastStatus        = ["STOPPED"]
      taskDefinitionArn = [for arn in values(local.family_arn) : { prefix = "${arn}:" }]
      "$or" = [
        { containers = { exitCode = [{ "anything-but" = [0] }] } },
        { containers = { exitCode = [{ exists = false }] } },
        { stopCode = ["TaskFailedToStart"] },
      ]
    }
  })
  tags = var.tags
}

resource "aws_cloudwatch_event_target" "failed" {
  rule       = aws_cloudwatch_event_rule.failed.name
  arn        = aws_sns_topic.alerts.arn
  depends_on = [aws_sns_topic_policy.alerts]
}

# The backstop for a run that never became a task, such as a launch that was refused. A finished
# pass prints one JSON line of counts, so no line for three intervals means nothing is finishing.
resource "aws_cloudwatch_log_metric_filter" "finished" {
  name           = "${local.prefix}-finished"
  log_group_name = aws_cloudwatch_log_group.main.name
  pattern        = "{ $.sent >= 0 }"
  metric_transformation {
    name      = "OkayToPayPassFinished"
    namespace = "${var.name}/okay-to-pay"
    value     = "1"
    unit      = "Count"
  }
}

# Only while the schedule is on, when silence means something. It can alarm once, between the
# schedule being enabled and its first finished pass.
resource "aws_cloudwatch_metric_alarm" "silent" {
  count               = var.schedule_enabled ? 1 : 0
  alarm_name          = "${local.prefix}-silent"
  alarm_description   = "No okay-to-pay pass has finished for three intervals. Check the ${local.prefix}-send schedule and the ${aws_cloudwatch_log_group.main.name} log group."
  namespace           = "${var.name}/okay-to-pay"
  metric_name         = "OkayToPayPassFinished"
  statistic           = "Sum"
  period              = var.interval_minutes * 60
  evaluation_periods  = 3
  datapoints_to_alarm = 3
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
  tags                = var.tags
  depends_on          = [aws_cloudwatch_log_metric_filter.finished, aws_sns_topic_policy.alerts]
}
