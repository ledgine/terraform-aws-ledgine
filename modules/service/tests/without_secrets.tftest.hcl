mock_provider "aws" {
  override_during = plan

  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }

  mock_data "aws_region" {
    defaults = { region = "us-west-2" }
  }

  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }

  mock_data "aws_caller_identity" {
    defaults = { account_id = "000000000000" }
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

run "stored_secrets_stay_the_default" {
  command = plan

  assert {
    condition = (
      [for s in jsondecode(aws_ecs_task_definition.web.container_definitions)[0].secrets : s.name] == ["AUTH_SECRET", "AUTH_MICROSOFT_ENTRA_ID_SECRET"] &&
      [for s in jsondecode(aws_ecs_task_definition.api.container_definitions)[0].secrets : s.name] == ["DATABASE_URL"] &&
      length(aws_iam_role_policy.api_database) == 0 &&
      !anytrue([for e in jsondecode(aws_ecs_task_definition.api.container_definitions)[0].environment : startswith(e.name, "DATABASE_")]) &&
      !anytrue([for e in jsondecode(aws_ecs_task_definition.web.container_definitions)[0].environment : startswith(e.name, "AUTH_OIDC_")])
    )
    error_message = "Without the new inputs the tasks read the same secrets as before."
  }
}

run "the_web_signs_in_with_a_statement" {
  command = plan

  variables {
    web_client_secret_arn = null
    web_sign_in_assertion = {
      issuer  = "https://issuer.example.org"
      key_arn = "arn:aws:kms:us-west-2:000000000000:key/11111111-1111-1111-1111-111111111111"
      subject = "example-web"
    }
  }

  assert {
    condition     = [for s in jsondecode(aws_ecs_task_definition.web.container_definitions)[0].secrets : s.name] == ["AUTH_SECRET"]
    error_message = "The web task must not read a client secret."
  }
  assert {
    condition = {
      for e in jsondecode(aws_ecs_task_definition.web.container_definitions)[0].environment : e.name => e.value if startswith(e.name, "AUTH_OIDC_")
      } == {
      AUTH_OIDC_ASSERTION          = "aws"
      AUTH_OIDC_ASSERTION_ISSUER   = "https://issuer.example.org"
      AUTH_OIDC_ASSERTION_KEY_ARN  = "arn:aws:kms:us-west-2:000000000000:key/11111111-1111-1111-1111-111111111111"
      AUTH_OIDC_ASSERTION_SUBJECT  = "example-web"
      AUTH_OIDC_ASSERTION_AUDIENCE = "api://AzureADTokenExchange"
    }
    error_message = "The web task must be told how to make its statement."
  }
}

run "one_way_to_sign_the_web_in" {
  command = plan

  variables {
    web_client_secret_arn = null
  }

  expect_failures = [var.web_client_secret_arn]
}

run "the_api_signs_in_to_the_database_with_its_role" {
  command = plan

  variables {
    database_iam = {
      address     = "db.example.org"
      resource_id = "db-EXAMPLE"
      user        = "ledgine_api"
      owner_role  = "ledgine_owner"
      database    = "ledgine"
    }
  }

  assert {
    condition     = length(jsondecode(aws_ecs_task_definition.api.container_definitions)[0].secrets) == 0
    error_message = "The API task must not read the password."
  }
  assert {
    condition = {
      for e in jsondecode(aws_ecs_task_definition.api.container_definitions)[0].environment : e.name => e.value if startswith(e.name, "DATABASE_")
      } == {
      DATABASE_AUTH        = "aws"
      DATABASE_AUTH_REGION = "us-west-2"
      DATABASE_ROLE        = "ledgine_owner"
      DATABASE_URL         = "postgresql+asyncpg://ledgine_api@db.example.org:5432/ledgine"
    }
    error_message = "The API task must be told to sign in with its role."
  }
  assert {
    condition     = jsondecode(aws_iam_role_policy.api_database[0].policy).Statement[0].Resource == "arn:aws:rds-db:us-west-2:000000000000:dbuser:db-EXAMPLE/ledgine_api"
    error_message = "The role may sign in as that one database user only."
  }
}
