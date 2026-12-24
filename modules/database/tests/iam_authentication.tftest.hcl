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

run "iam_sign_in_is_off_until_asked" {
  command = plan

  assert {
    condition     = aws_db_instance.main.iam_database_authentication_enabled != true
    error_message = "An existing module call must not change how the database is signed in to."
  }
}

run "iam_sign_in_can_be_added" {
  command = plan

  variables {
    iam_authentication = true
  }

  assert {
    condition     = aws_db_instance.main.iam_database_authentication_enabled == true
    error_message = "The instance must accept IAM tokens."
  }
}
