mock_provider "aws" {
  override_during = plan

  mock_data "aws_caller_identity" {
    defaults = { account_id = "000000000000" }
  }

  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }

  mock_resource "aws_cloudfront_distribution" {
    defaults = { domain_name = "mock.cloudfront.example" }
  }
}

mock_provider "archive" {}

variables {
  name                  = "example"
  writer_principal_arns = ["arn:aws:iam::000000000000:role/writer"]
  signer_role_arns      = ["arn:aws:iam::000000000000:role/signer"]
}

run "defaults_keep_the_derived_names" {
  command = plan

  assert {
    condition = (
      aws_s3_bucket.issuer.bucket == "example-oidc-issuer-000000000000" &&
      aws_kms_alias.signing.name == "alias/example-oidc-signing" &&
      aws_cloudfront_origin_access_control.issuer.name == "example-oidc-issuer" &&
      aws_iam_role.publisher.name == "example-oidc-publisher" &&
      aws_lambda_function.publisher.function_name == "example-oidc-publisher"
    )
    error_message = "With no overrides every name must stay what the name input derives."
  }
}

run "overrides_set_only_the_named_resources" {
  command = plan

  variables {
    names = {
      bucket    = "twin-oidc-issuer-000000000000"
      publisher = "twin-oidc-publisher"
    }
  }

  assert {
    condition = (
      aws_s3_bucket.issuer.bucket == "twin-oidc-issuer-000000000000" &&
      aws_iam_role.publisher.name == "twin-oidc-publisher" &&
      aws_lambda_function.publisher.function_name == "twin-oidc-publisher" &&
      aws_kms_alias.signing.name == "alias/example-oidc-signing" &&
      aws_cloudfront_origin_access_control.issuer.name == "example-oidc-issuer"
    )
    error_message = "An override must change its own resource and leave every other name alone."
  }
}

run "rejects_an_empty_override" {
  command = plan

  variables {
    names = { kms_alias = "" }
  }

  expect_failures = [var.names]
}
