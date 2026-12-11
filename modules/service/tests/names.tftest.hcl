mock_provider "aws" {
  override_during = plan

  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }

  mock_data "aws_region" {
    defaults = { region = "us-west-2" }
  }

  mock_resource "aws_secretsmanager_secret" {
    defaults = { arn = "arn:aws:secretsmanager:us-west-2:000000000000:secret:synthetic" }
  }
}

mock_provider "random" {}

variables {
  name                       = "demo"
  vpc_id                     = "vpc-0123456789abcdef0"
  subnet_ids                 = ["subnet-0123456789abcdef0"]
  alb_security_group_id      = "sg-0123456789abcdef0"
  web_target_group_arn       = "arn:aws:elasticloadbalancing:us-west-2:000000000000:targetgroup/web/0000000000000000"
  database_security_group_id = "sg-1234567890abcdef0"
  database_url_secret_arn    = "arn:aws:secretsmanager:us-west-2:000000000000:secret:database"
  kms_key_arn                = "arn:aws:kms:us-west-2:000000000000:key/00000000-0000-0000-0000-000000000000"
  api_image                  = "ledgine-api:synthetic"
  web_image                  = "ledgine-web:synthetic"
  web_url                    = "https://ledgine.example.org"
  tenant_id                  = "00000000-0000-0000-0000-000000000001"
  api_client_id              = "00000000-0000-0000-0000-000000000002"
  web_client_id              = "00000000-0000-0000-0000-000000000003"
  web_client_secret_arn      = "arn:aws:secretsmanager:us-west-2:000000000000:secret:web"
  admin_role                 = "admin"
  api_url                    = "https://api.example.org"
  api_target_group_arn       = "arn:aws:elasticloadbalancing:us-west-2:000000000000:targetgroup/api/0000000000000000"
  api_alb_security_group_id  = "sg-2345678901abcdef0"
  environment_label          = "demo"
  time_zone                  = "Europe/London"
}

run "defaults_keep_the_derived_names" {
  command = plan

  assert {
    condition = (
      aws_ecs_cluster.main.name == "demo" &&
      aws_cloudwatch_log_group.service["api"].name == "/demo/api" &&
      aws_cloudwatch_log_group.service["web"].name == "/demo/web" &&
      aws_security_group.tasks.name == "demo-tasks" &&
      aws_secretsmanager_secret.auth.name == "/demo/web-session-secret" &&
      aws_iam_role.execution.name == "demo-task-execution" &&
      aws_iam_role.api_execution.name == "demo-api-task-execution" &&
      aws_iam_role.task.name == "demo-task" &&
      aws_iam_role.api_task.name == "demo-api-task" &&
      aws_ecs_task_definition.api.family == "demo-api" &&
      aws_ecs_task_definition.web.family == "demo-web"
    )
    error_message = "With no overrides every name must stay what the name input derives."
  }
}

run "overrides_set_only_the_named_resources" {
  command = plan

  variables {
    names = {
      cluster          = "twin"
      log_group_prefix = "/twin"
      api_family       = "twin-api"
    }
  }

  assert {
    condition = (
      aws_ecs_cluster.main.name == "twin" &&
      aws_cloudwatch_log_group.service["api"].name == "/twin/api" &&
      aws_ecs_task_definition.api.family == "twin-api" &&
      aws_ecs_task_definition.web.family == "demo-web" &&
      aws_iam_role.task.name == "demo-task" &&
      aws_security_group.tasks.name == "demo-tasks"
    )
    error_message = "An override must change its own resource and leave every other name alone."
  }
}

run "rejects_an_empty_override" {
  command = plan

  variables {
    names = { cluster = "" }
  }

  expect_failures = [var.names]
}
