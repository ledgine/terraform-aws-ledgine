mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-west-2a", "us-west-2b", "us-west-2c"] }
  }
}

variables {
  name         = "example"
  vpc_cidr     = "10.20.0.0/16"
  repositories = ["api", "web", "import"]
}

run "the_default_keeps_the_newest_thirty" {
  command = plan

  assert {
    condition = length(aws_ecr_lifecycle_policy.image) == 3 && alltrue([
      for p in aws_ecr_lifecycle_policy.image : p.policy == jsonencode({
        rules = [{
          rulePriority = 1
          description  = "Keep the last 30 images"
          selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 30 }
          action       = { type = "expire" }
        }]
      })
    ])
    error_message = "An existing caller must plan no change."
  }
}

run "no_rule_can_expire_a_tagged_image" {
  command = plan

  variables {
    keep_tagged_images = true
  }

  assert {
    condition = length(aws_ecr_lifecycle_policy.image) == 3 && alltrue([
      for p in aws_ecr_lifecycle_policy.image : alltrue([
        for r in jsondecode(p.policy).rules : r.selection.tagStatus == "untagged"
      ])
    ])
    error_message = "With keep_tagged_images every rule of every repository must select untagged images only."
  }
}
