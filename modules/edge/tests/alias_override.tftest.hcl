mock_provider "aws" {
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
  api_public        = true
  zone_id           = "ZMAIN"
  vpc_id            = "vpc-0123456789abcdef0"
  vpc_cidr          = "10.0.0.0/16"
  public_subnet_ids = ["subnet-aaaa", "subnet-bbbb"]
  extra_host_names  = [{ name = "shop.example.org", zone_id = "ZMAIN" }]
}

run "default_keeps_every_record_on_this_modules_balancers" {
  command = plan

  assert {
    condition = alltrue([
      aws_route53_record.web.alias[0].name == aws_lb.main.dns_name,
      aws_route53_record.api.alias[0].name == aws_lb.main.dns_name,
      aws_route53_record.extra["shop.example.org"].alias[0].name == aws_lb.main.dns_name,
    ])
    error_message = "With no override every alias record points at this module's balancer."
  }
}

run "override_points_the_web_api_and_extra_records_elsewhere" {
  command = plan

  variables {
    alias_target_override = {
      dns_name = "other-1.us-west-2.elb.amazonaws.com"
      zone_id  = "ZOTHERLB"
    }
  }

  assert {
    condition = alltrue([
      aws_route53_record.web.alias[0].name == "other-1.us-west-2.elb.amazonaws.com",
      aws_route53_record.api.alias[0].name == "other-1.us-west-2.elb.amazonaws.com",
      aws_route53_record.extra["shop.example.org"].alias[0].name == "other-1.us-west-2.elb.amazonaws.com",
      aws_route53_record.web.alias[0].zone_id == "ZOTHERLB",
      aws_route53_record.api.alias[0].zone_id == "ZOTHERLB",
      aws_route53_record.extra["shop.example.org"].alias[0].zone_id == "ZOTHERLB",
    ])
    error_message = "The override moves the alias target of the web, API and extra-host records."
  }

  assert {
    condition     = aws_acm_certificate.web.domain_name == "app.example.org" && aws_lb.main.internal == false
    error_message = "The override changes only the record targets; this module's own resources stay."
  }
}
