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
}

run "no_extra_hosts_adds_nothing" {
  command = plan

  assert {
    condition     = length(aws_acm_certificate.extra) == 0 && length(aws_lb_listener_certificate.extra) == 0 && length(aws_route53_record.extra) == 0
    error_message = "With no extra host names the module must plan no extra resources."
  }
  assert {
    condition     = output.web_urls == ["https://app.example.org"]
    error_message = "web_urls must hold only the main host."
  }
  assert {
    condition     = output.external_dns_records == {}
    error_message = "external_dns_records must be empty."
  }
}

run "in_zone_and_external_hosts" {
  command = plan

  variables {
    extra_host_names = [
      { name = "shop.example.org", zone_id = "ZMAIN" },
      { name = "store.example.org", zone_id = "ZOTHER" },
      { name = "go.example.net" },
      { name = "ready.example.net", validated = true },
    ]
  }

  assert {
    condition     = length(aws_acm_certificate.extra) == 4
    error_message = "Every extra host name gets its own certificate."
  }
  assert {
    condition     = toset(keys(aws_route53_record.extra)) == toset(["shop.example.org", "store.example.org"])
    error_message = "Only names in a managed zone get records."
  }
  assert {
    condition     = aws_route53_record.extra["store.example.org"].zone_id == "ZOTHER"
    error_message = "Records go in the zone given for that name."
  }
  assert {
    condition     = toset(keys(aws_lb_listener_certificate.extra)) == toset(["shop.example.org", "store.example.org", "ready.example.net"])
    error_message = "An external certificate attaches only once marked validated."
  }
  assert {
    condition     = toset(keys(output.external_dns_records)) == toset(["go.example.net", "ready.example.net"])
    error_message = "external_dns_records lists exactly the names outside a managed zone."
  }
  assert {
    condition     = output.external_dns_records["go.example.net"].host.value == "mock-0.us-west-2.elb.amazonaws.com" && output.external_dns_records["go.example.net"].validation.type == "CNAME"
    error_message = "external_dns_records gives the validation CNAME and the load balancer to point at."
  }
  assert {
    condition     = output.web_urls == ["https://app.example.org", "https://shop.example.org", "https://store.example.org", "https://go.example.net", "https://ready.example.net"]
    error_message = "web_urls lists the main host then each extra host."
  }
}

run "rejects_duplicate_names" {
  command = plan
  variables {
    extra_host_names = [{ name = "shop.example.org" }, { name = "shop.example.org" }]
  }
  expect_failures = [var.extra_host_names]
}

run "rejects_main_host_name" {
  command = plan
  variables {
    extra_host_names = [{ name = "app.example.org" }]
  }
  expect_failures = [var.extra_host_names]
}

run "rejects_invalid_name" {
  command = plan
  variables {
    extra_host_names = [{ name = "Not A Host" }]
  }
  expect_failures = [var.extra_host_names]
}
