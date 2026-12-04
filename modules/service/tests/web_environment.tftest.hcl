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

run "current_and_older_web_images_receive_identical_settings" {
  command = plan

  assert {
    condition = {
      for env in jsondecode(aws_ecs_task_definition.web.container_definitions)[0].environment :
      env.name => env.value if startswith(env.name, "LEDGINE_") || startswith(env.name, "CELLARUM_")
      } == {
      LEDGINE_DEV_LOGIN    = "false"
      LEDGINE_API_SCOPE    = "api://00000000-0000-0000-0000-000000000002/access_as_user"
      LEDGINE_ENVIRONMENT  = "demo"
      LEDGINE_TIME_ZONE    = "Europe/London"
      CELLARUM_DEV_LOGIN   = "false"
      CELLARUM_API_SCOPE   = "api://00000000-0000-0000-0000-000000000002/access_as_user"
      CELLARUM_ENVIRONMENT = "demo"
      CELLARUM_TIME_ZONE   = "Europe/London"
    }
    error_message = "New and legacy web variable names must carry the same four values."
  }
  assert {
    condition = {
      for env in jsondecode(aws_ecs_task_definition.web.container_definitions)[0].environment :
      env.name => env.value if !startswith(env.name, "LEDGINE_") && !startswith(env.name, "CELLARUM_")
      } == {
      API_URL                        = var.api_url
      AUTH_URL                       = var.web_url
      AUTH_TRUST_HOST                = "true"
      AUTH_MICROSOFT_ENTRA_ID_ID     = var.web_client_id
      AUTH_MICROSOFT_ENTRA_ID_ISSUER = "https://login.microsoftonline.com/${var.tenant_id}/v2.0"
    }
    error_message = "Default web authentication must still use the configured URL."
  }
}

run "ledgine_only_images_keep_sign_in_controls" {
  command = plan

  variables {
    name                         = "ledgine"
    app_tag                      = "ledgine"
    web_legacy_environment_names = false
    web_sign_in_follows_host     = true
  }

  assert {
    condition = (
      aws_ecs_cluster.main.name == "ledgine" &&
      aws_ecs_cluster.main.tags["app"] == "ledgine" &&
      aws_ecs_task_definition.web.family == "ledgine-web" &&
      aws_ecs_task_definition.api.family == "ledgine-api"
    )
    error_message = "First-install inputs must set the Ledgine cluster name, task families, and app tag."
  }
  assert {
    condition = {
      for env in jsondecode(aws_ecs_task_definition.web.container_definitions)[0].environment :
      env.name => env.value if startswith(env.name, "LEDGINE_") || startswith(env.name, "CELLARUM_")
      } == {
      LEDGINE_DEV_LOGIN   = "false"
      LEDGINE_API_SCOPE   = "api://00000000-0000-0000-0000-000000000002/access_as_user"
      LEDGINE_ENVIRONMENT = "demo"
      LEDGINE_TIME_ZONE   = "Europe/London"
    }
    error_message = "An opted-in web revision must carry only the current names with the original values."
  }
  assert {
    condition = {
      for env in jsondecode(aws_ecs_task_definition.web.container_definitions)[0].environment :
      env.name => env.value if contains(["AUTH_URL", "WEB_URL"], env.name)
    } == { WEB_URL = var.web_url }
    error_message = "Host-based sign-in must keep WEB_URL without an AUTH_URL override."
  }
}
