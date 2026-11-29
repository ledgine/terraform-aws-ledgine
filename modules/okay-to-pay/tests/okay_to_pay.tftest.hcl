mock_provider "aws" {
  override_during = plan

  mock_data "aws_region" {
    defaults = { region = "us-west-2" }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "000000000000" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::000000000000:role/mock" }
  }
  mock_resource "aws_sns_topic" {
    defaults = { arn = "arn:aws:sns:us-west-2:000000000000:mock" }
  }
}

variables {
  name                    = "demo"
  api_image               = "registry.example.org/api:1@sha256:0000000000000000000000000000000000000000000000000000000000000000"
  cluster_arn             = "arn:aws:ecs:us-west-2:000000000000:cluster/demo"
  subnet_ids              = ["subnet-aaaa"]
  security_group_id       = "sg-aaaa"
  database_url_secret_arn = "arn:aws:secretsmanager:us-west-2:000000000000:secret:/demo/database-url-abcdef"
  kms_key_arn             = "arn:aws:kms:us-west-2:000000000000:key/00000000-0000-0000-0000-000000000000"
  domain_id               = "11111111-1111-1111-1111-111111111111"
  web_url                 = "https://app.example.org"
}

run "off_by_default" {
  command = plan

  assert {
    condition     = output.schedule_states == { send = "DISABLED" }
    error_message = "By default there must be one schedule, and it must be disabled."
  }
  assert {
    condition = alltrue([
      for e in jsondecode(aws_ecs_task_definition.main["send"].container_definitions)[0].environment :
      e.value == "disabled" if contains(["MAIL_TRANSPORT", "TEAMS_TRANSPORT"], e.name)
    ])
    error_message = "Mail and Teams must be disabled by default."
  }
  assert {
    condition = length([
      for e in jsondecode(aws_ecs_task_definition.main["send"].container_definitions)[0].environment :
      e if can(regex("^(GRAPH_|MAIL_FROM|TEAMS_CHANNELS)", e.name))
    ]) == 0
    error_message = "Nothing about delivery may reach the task while it is off."
  }
  assert {
    condition     = length(aws_iam_role_policy.sign) == 0
    error_message = "No role may sign while delivery is off."
  }
  assert {
    condition     = length(aws_cloudwatch_metric_alarm.silent) == 0
    error_message = "A disabled schedule must not alarm on silence."
  }
  assert {
    condition     = jsondecode(aws_ecs_task_definition.main["send"].container_definitions)[0].command == ["python", "-m", "app.send_okay_to_pay", "--domain-id", "11111111-1111-1111-1111-111111111111"]
    error_message = "The task must run the app's own command for the one domain."
  }
  assert {
    condition     = jsondecode(aws_ecs_task_definition.main["send"].container_definitions)[0].secrets == [{ name = "DATABASE_URL", valueFrom = "arn:aws:secretsmanager:us-west-2:000000000000:secret:/demo/database-url-abcdef" }]
    error_message = "The database URL must be the task's only secret, held by reference."
  }
}

run "configured_but_not_enabled_stays_off" {
  command = plan

  variables {
    mail = {
      from            = "sender@example.org"
      tenant_id       = "tenant"
      client_id       = "client"
      issuer_url      = "https://mail-issuer.example.org"
      signing_key_arn = "arn:aws:kms:us-west-2:000000000000:key/11111111-1111-1111-1111-111111111111"
    }
  }

  assert {
    condition     = output.schedule_states == { send = "DISABLED" } && length(aws_iam_role_policy.sign) == 0
    error_message = "Mail settings alone must not turn anything on."
  }
  assert {
    condition     = contains(jsondecode(aws_ecs_task_definition.main["send"].container_definitions)[0].environment, { name = "MAIL_TRANSPORT", value = "disabled" })
    error_message = "Mail must stay disabled until mail_enabled."
  }
}

run "delivery_on_schedule_off" {
  command = plan

  variables {
    mail_enabled  = true
    teams_enabled = true
    environment   = { OWN_PAYEES = "[\"own\"]" }
    mail = {
      from            = "sender@example.org"
      tenant_id       = "tenant"
      client_id       = "client"
      issuer_url      = "https://mail-issuer.example.org"
      signing_key_arn = "arn:aws:kms:us-west-2:000000000000:key/11111111-1111-1111-1111-111111111111"
    }
    teams = {
      channel         = "Procurement"
      post_card_url   = "https://cards.example.org/post"
      audience        = "cards"
      tenant_id       = "tenant"
      client_id       = "cards-client"
      issuer_url      = "https://cards-issuer.example.org"
      signing_key_arn = "arn:aws:kms:us-west-2:000000000000:key/22222222-2222-2222-2222-222222222222"
    }
  }

  assert {
    condition     = output.schedule_states == { send = "DISABLED", cards = "DISABLED" }
    error_message = "Turning delivery on must not start a schedule."
  }
  assert {
    condition = (
      jsondecode(aws_iam_role_policy.sign["send"].policy).Statement[0].Resource == "arn:aws:kms:us-west-2:000000000000:key/11111111-1111-1111-1111-111111111111"
      && jsondecode(aws_iam_role_policy.sign["cards"].policy).Statement[0].Resource == "arn:aws:kms:us-west-2:000000000000:key/22222222-2222-2222-2222-222222222222"
    )
    error_message = "Each task must sign with its own key only."
  }
  assert {
    condition = length([
      for e in jsondecode(aws_ecs_task_definition.main["cards"].container_definitions)[0].environment :
      e if can(regex("^(GRAPH_|MAIL_FROM)", e.name))
    ]) == 0
    error_message = "The cards task must not get any mail settings."
  }
  assert {
    condition     = contains(jsondecode(aws_ecs_task_definition.main["send"].container_definitions)[0].environment, { name = "TEAMS_CHANNELS", value = "{\"11111111-1111-1111-1111-111111111111\":{\"procurement\":\"Procurement\"}}" })
    error_message = "Only the domain's procurement topic may have a channel."
  }
  assert {
    condition     = contains(jsondecode(aws_ecs_task_definition.main["send"].container_definitions)[0].environment, { name = "OWN_PAYEES", value = "[\"own\"]" })
    error_message = "Other API settings must reach the task."
  }
}

run "everything_on" {
  command = plan

  variables {
    schedule_enabled    = true
    handover_verified   = true
    mail_enabled        = true
    alert_subscriptions = { operators = { protocol = "email", endpoint = "operators@example.org" } }
    mail = {
      from            = "sender@example.org"
      tenant_id       = "tenant"
      client_id       = "client"
      issuer_url      = "https://mail-issuer.example.org"
      signing_key_arn = "arn:aws:kms:us-west-2:000000000000:key/11111111-1111-1111-1111-111111111111"
    }
  }

  assert {
    condition     = output.schedule_states == { send = "ENABLED" }
    error_message = "The schedule must be enabled."
  }
  assert {
    condition     = aws_scheduler_schedule.main["send"].schedule_expression == "rate(5 minutes)" && aws_scheduler_schedule.main["send"].target[0].retry_policy[0].maximum_retry_attempts == 0
    error_message = "It must run every five minutes and never retry a launch."
  }
  assert {
    condition     = aws_cloudwatch_metric_alarm.silent[0].treat_missing_data == "breaching" && length(aws_sns_topic_subscription.alerts) == 1
    error_message = "Silence must alarm, and someone must be subscribed."
  }
}

run "schedule_needs_mail" {
  command = plan
  variables {
    schedule_enabled    = true
    handover_verified   = true
    alert_subscriptions = { operators = { protocol = "email", endpoint = "operators@example.org" } }
  }
  expect_failures = [aws_scheduler_schedule.main]
}

run "schedule_needs_the_handover" {
  command = plan
  variables {
    schedule_enabled    = true
    mail_enabled        = true
    alert_subscriptions = { operators = { protocol = "email", endpoint = "operators@example.org" } }
    mail = {
      from            = "sender@example.org"
      tenant_id       = "tenant"
      client_id       = "client"
      issuer_url      = "https://mail-issuer.example.org"
      signing_key_arn = "arn:aws:kms:us-west-2:000000000000:key/11111111-1111-1111-1111-111111111111"
    }
  }
  expect_failures = [aws_scheduler_schedule.main]
}

run "schedule_needs_an_alert_subscription" {
  command = plan
  variables {
    schedule_enabled  = true
    handover_verified = true
    mail_enabled      = true
    mail = {
      from            = "sender@example.org"
      tenant_id       = "tenant"
      client_id       = "client"
      issuer_url      = "https://mail-issuer.example.org"
      signing_key_arn = "arn:aws:kms:us-west-2:000000000000:key/11111111-1111-1111-1111-111111111111"
    }
  }
  expect_failures = [aws_scheduler_schedule.main]
}

run "mail_enabled_needs_mail" {
  command = plan
  variables { mail_enabled = true }
  expect_failures = [aws_ecs_task_definition.main]
}

run "teams_enabled_needs_teams" {
  command = plan
  variables { teams_enabled = true }
  expect_failures = [aws_ecs_task_definition.main]
}

run "mail_and_teams_need_separate_keys" {
  command = plan
  variables {
    mail = {
      from            = "sender@example.org"
      tenant_id       = "tenant"
      client_id       = "client"
      issuer_url      = "https://mail-issuer.example.org"
      signing_key_arn = "arn:aws:kms:us-west-2:000000000000:key/11111111-1111-1111-1111-111111111111"
    }
    teams = {
      channel         = "Procurement"
      post_card_url   = "https://cards.example.org/post"
      audience        = "cards"
      tenant_id       = "tenant"
      client_id       = "cards-client"
      issuer_url      = "https://mail-issuer.example.org"
      signing_key_arn = "arn:aws:kms:us-west-2:000000000000:key/11111111-1111-1111-1111-111111111111"
    }
  }
  expect_failures = [aws_ecs_task_definition.main]
}

run "delivery_settings_cannot_come_from_environment" {
  command = plan
  variables { environment = { MAIL_TRANSPORT = "graph" } }
  expect_failures = [var.environment]
}

run "the_image_must_be_pinned" {
  command = plan
  variables { api_image = "registry.example.org/api:latest" }
  expect_failures = [var.api_image]
}
