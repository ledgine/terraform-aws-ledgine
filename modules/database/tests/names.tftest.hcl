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

run "defaults_keep_the_derived_names" {
  command = plan

  assert {
    condition = (
      aws_security_group.database.name == "example-database" &&
      aws_security_group.database.tags["Name"] == "example-database" &&
      aws_db_subnet_group.main.name == "example" &&
      aws_db_parameter_group.main.name == "example-pg16" &&
      aws_db_instance.main.identifier == "example" &&
      aws_db_instance.main.final_snapshot_identifier == "example-final" &&
      aws_secretsmanager_secret.database_url.name == "/example/database-url"
    )
    error_message = "With no overrides every name must stay what the name input derives."
  }
}

run "overrides_set_only_the_named_resources" {
  command = plan

  variables {
    names = {
      security_group  = "twin-database"
      parameter_group = "twin-pg16"
    }
  }

  assert {
    condition = (
      aws_security_group.database.name == "twin-database" &&
      aws_db_parameter_group.main.name == "twin-pg16" &&
      aws_db_subnet_group.main.name == "example" &&
      aws_db_instance.main.identifier == "example" &&
      aws_db_instance.main.final_snapshot_identifier == "example-final" &&
      aws_secretsmanager_secret.database_url.name == "/example/database-url"
    )
    error_message = "An override must change its own resource and leave every other name alone."
  }
}

run "rejects_an_empty_override" {
  command = plan

  variables {
    names = { subnet_group = "" }
  }

  expect_failures = [var.names]
}
