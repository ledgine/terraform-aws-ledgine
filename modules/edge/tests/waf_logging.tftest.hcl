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

run "waf_logs_redact_every_credential_header" {
  command = plan

  assert {
    condition = jsonencode(sort(flatten([
      for f in aws_wafv2_web_acl_logging_configuration.main[0].redacted_fields : [for h in f.single_header : h.name]
    ]))) == jsonencode(["authorization", "cookie", "x-api-key"])
    error_message = "WAF logs must redact the authorization, cookie and x-api-key headers."
  }
}
