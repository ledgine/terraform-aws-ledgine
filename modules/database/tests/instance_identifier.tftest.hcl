mock_provider "aws" {}
mock_provider "random" {}

variables {
  name              = "example"
  vpc_id            = "vpc-12345678"
  subnet_ids        = ["subnet-12345678", "subnet-90abcdef"]
  kms_key_arn       = "arn:aws:kms:us-east-1:123456789012:key/12345678-1234-1234-1234-123456789012"
  database_name     = "example_db"
  database_username = "example_user"
}

run "inherits_the_deployment_name_by_default" {
  command = plan

  assert {
    condition     = aws_db_instance.main.identifier == "example"
    error_message = "An existing module call keeps its deployment name as the database identifier."
  }
}

run "sets_only_the_instance_identifier" {
  command = plan

  variables {
    database_identifier = "renamed-example"
  }

  assert {
    condition = (
      aws_db_instance.main.identifier == "renamed-example" &&
      aws_db_instance.main.db_name == "example_db" &&
      aws_db_instance.main.username == "example_user" &&
      aws_security_group.database.name == "example-database" &&
      aws_db_subnet_group.main.name == "example" &&
      aws_db_parameter_group.main.name == "example-pg16" &&
      aws_secretsmanager_secret.database_url.name == "/example/database-url"
    )
    error_message = "The instance identifier override must leave logical database and companion resource names alone."
  }
}

run "rejects_an_invalid_instance_identifier" {
  command = plan

  variables {
    database_identifier = "example--database"
  }

  expect_failures = [var.database_identifier]
}
