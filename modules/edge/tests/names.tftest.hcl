mock_provider "aws" {
  # The real provider knows validation options at plan time; mirror that.
  override_during = plan

  mock_resource "aws_acm_certificate" {
    defaults = {
      arn = "arn:aws:acm:us-west-2:000000000000:certificate/mock"
      domain_validation_options = [{
        domain_name           = "mock.example.org"
        resource_record_name  = "_mock.example.org."
        resource_record_type  = "CNAME"
        resource_record_value = "_mock.acm-validations.aws."
      }]
    }
  }
  mock_resource "aws_lb" {
    defaults = {
      arn      = "arn:aws:elasticloadbalancing:us-west-2:000000000000:loadbalancer/app/mock/0"
      dns_name = "mock-0.us-west-2.elb.amazonaws.com"
      zone_id  = "ZMOCKLB"
    }
  }
  mock_resource "aws_route53_record" {
    defaults = {
      fqdn = "_mock.example.org"
    }
  }
}

variables {
  name              = "demo"
  host_name         = "app.example.org"
  api_host_name     = "api.example.org"
  zone_id           = "ZMAIN"
  vpc_id            = "vpc-0123456789abcdef0"
  vpc_cidr          = "10.0.0.0/16"
  public_subnet_ids = ["subnet-aaaa", "subnet-bbbb"]
  api_public        = true
  waf_mode          = "count"
}

run "defaults_keep_the_derived_names" {
  command = plan

  assert {
    condition = (
      aws_security_group.alb.name == "demo-alb" &&
      aws_security_group.alb.tags["Name"] == "demo-alb" &&
      aws_lb.main.name == "demo" &&
      aws_lb_target_group.web.name == "demo-web" &&
      aws_security_group.api.name == "demo-api-alb" &&
      aws_lb.api.name == "demo-api" &&
      aws_lb_target_group.api.name == "demo-api" &&
      aws_lb_target_group.api_public[0].name == "demo-api-public" &&
      aws_wafv2_web_acl.main[0].name == "demo" &&
      aws_wafv2_web_acl.main[0].visibility_config[0].metric_name == "demo" &&
      aws_cloudwatch_log_group.waf[0].name == "aws-waf-logs-demo"
    )
    error_message = "With no overrides every name must stay what the name input derives."
  }
}

run "overrides_set_only_the_named_resources" {
  command = plan

  variables {
    names = {
      load_balancer = "twin"
      waf_acl       = "twin"
      waf_log_group = "aws-waf-logs-twin"
    }
  }

  assert {
    condition = (
      aws_lb.main.name == "twin" &&
      aws_wafv2_web_acl.main[0].name == "twin" &&
      aws_cloudwatch_log_group.waf[0].name == "aws-waf-logs-twin" &&
      aws_security_group.alb.name == "demo-alb" &&
      aws_lb.api.name == "demo-api" &&
      aws_wafv2_web_acl.main[0].visibility_config[0].metric_name == "demo"
    )
    error_message = "An override must change its own resource and leave every other name alone."
  }
}

run "rejects_an_empty_override" {
  command = plan

  variables {
    names = { api_target_group = "" }
  }

  expect_failures = [var.names]
}
