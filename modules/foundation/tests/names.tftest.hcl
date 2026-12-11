mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-west-2a", "us-west-2b", "us-west-2c"] }
  }
}

variables {
  name     = "example"
  vpc_cidr = "10.20.0.0/16"
}

run "defaults_keep_the_derived_names" {
  command = plan

  assert {
    condition = (
      aws_kms_alias.main.name == "alias/example" &&
      aws_vpc.main.tags["Name"] == "example" &&
      aws_internet_gateway.main.tags["Name"] == "example" &&
      aws_subnet.public[0].tags["Name"] == "example-public-0" &&
      aws_subnet.public[1].tags["Name"] == "example-public-1" &&
      aws_subnet.private[0].tags["Name"] == "example-private-0" &&
      aws_route_table.public.tags["Name"] == "example-public" &&
      aws_route_table.private.tags["Name"] == "example-private" &&
      aws_ecr_repository.image["api"].name == "example/api" &&
      aws_ecr_repository.image["web"].name == "example/web"
    )
    error_message = "With no overrides every name must stay what the name input derives."
  }
}

run "overrides_set_only_the_named_resources" {
  command = plan

  variables {
    names = {
      kms_alias  = "alias/twin"
      ecr_prefix = "twin"
    }
  }

  assert {
    condition = (
      aws_kms_alias.main.name == "alias/twin" &&
      aws_ecr_repository.image["api"].name == "twin/api" &&
      aws_vpc.main.tags["Name"] == "example" &&
      aws_route_table.public.tags["Name"] == "example-public"
    )
    error_message = "An override must change its own resource and leave every other name alone."
  }
}

run "rejects_an_empty_override" {
  command = plan

  variables {
    names = { vpc = "" }
  }

  expect_failures = [var.names]
}
