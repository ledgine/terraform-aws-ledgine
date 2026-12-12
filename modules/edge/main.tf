terraform {
  required_version = ">= 1.9"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

locals {
  n = {
    alb_security_group      = coalesce(var.names.alb_security_group, "${var.name}-alb")
    load_balancer           = coalesce(var.names.load_balancer, var.name)
    web_target_group        = coalesce(var.names.web_target_group, "${var.name}-web")
    api_security_group      = coalesce(var.names.api_security_group, "${var.name}-api-alb")
    api_load_balancer       = coalesce(var.names.api_load_balancer, "${var.name}-api")
    api_target_group        = coalesce(var.names.api_target_group, "${var.name}-api")
    api_public_target_group = coalesce(var.names.api_public_target_group, "${var.name}-api-public")
    waf_acl                 = coalesce(var.names.waf_acl, var.name)
    waf_metric              = coalesce(var.names.waf_metric, var.name)
    waf_rule_metric_prefix  = coalesce(var.names.waf_rule_metric_prefix, var.name)
    waf_rate_limit_metric   = coalesce(var.names.waf_rate_limit_metric, "${var.name}-rate-limit")
    waf_log_group           = coalesce(var.names.waf_log_group, "aws-waf-logs-${var.name}")
  }
  tags = merge(var.tags, { app = var.app_tag })
}

resource "aws_acm_certificate" "web" {
  domain_name       = var.host_name
  validation_method = "DNS"
  tags              = local.tags
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "validation" {
  for_each = { for o in aws_acm_certificate.web.domain_validation_options : o.domain_name => o }
  zone_id  = var.zone_id
  name     = each.value.resource_record_name
  type     = each.value.resource_record_type
  records  = [each.value.resource_record_value]
  ttl      = 300
}

resource "aws_acm_certificate_validation" "web" {
  certificate_arn         = aws_acm_certificate.web.arn
  validation_record_fqdns = [for r in aws_route53_record.validation : r.fqdn]
}

resource "aws_security_group" "alb" {
  name        = local.n.alb_security_group
  description = "${var.name} load balancer"
  vpc_id      = var.vpc_id
  tags        = merge(local.tags, { Name = local.n.alb_security_group })
}

resource "aws_vpc_security_group_ingress_rule" "https" {
  for_each          = toset(var.allowed_cidrs)
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_ingress_rule" "http" {
  for_each          = toset(var.allowed_cidrs)
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_egress_rule" "vpc" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = var.vpc_cidr
  ip_protocol       = "-1"
}

resource "aws_lb" "main" {
  name                       = local.n.load_balancer
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.alb.id]
  subnets                    = var.public_subnet_ids
  drop_invalid_header_fields = true
  enable_deletion_protection = var.deletion_protection
  tags                       = local.tags
}

resource "aws_lb_target_group" "web" {
  name                 = local.n.web_target_group
  port                 = 3000
  protocol             = "HTTP"
  target_type          = "ip"
  vpc_id               = var.vpc_id
  deregistration_delay = 15
  health_check {
    path                = "/signin"
    matcher             = "200-399"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    interval            = 15
  }
  tags = local.tags
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.main.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate_validation.web.certificate_arn
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}

resource "aws_route53_record" "web" {
  zone_id = var.zone_id
  name    = var.host_name
  type    = "A"
  alias {
    name                   = var.alias_target_override == null ? aws_lb.main.dns_name : var.alias_target_override.dns_name
    zone_id                = var.alias_target_override == null ? aws_lb.main.zone_id : var.alias_target_override.zone_id
    evaluate_target_health = false
  }
}

# The API sits behind an internal load balancer: reachable only from inside the VPC, and only
# over TLS, so bearer tokens never cross the network in clear text. Its name lives in the same
# public zone and resolves to private addresses.
resource "aws_acm_certificate" "api" {
  domain_name       = var.api_host_name
  validation_method = "DNS"
  tags              = local.tags
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "api_validation" {
  for_each = { for o in aws_acm_certificate.api.domain_validation_options : o.domain_name => o }
  zone_id  = var.zone_id
  name     = each.value.resource_record_name
  type     = each.value.resource_record_type
  records  = [each.value.resource_record_value]
  ttl      = 300
}

resource "aws_acm_certificate_validation" "api" {
  certificate_arn         = aws_acm_certificate.api.arn
  validation_record_fqdns = [for r in aws_route53_record.api_validation : r.fqdn]
}

resource "aws_security_group" "api" {
  name        = local.n.api_security_group
  description = "${var.name} internal API load balancer"
  vpc_id      = var.vpc_id
  tags        = merge(local.tags, { Name = local.n.api_security_group })
}

resource "aws_vpc_security_group_ingress_rule" "api_https" {
  security_group_id = aws_security_group.api.id
  cidr_ipv4         = var.vpc_cidr
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_egress_rule" "api_vpc" {
  security_group_id = aws_security_group.api.id
  cidr_ipv4         = var.vpc_cidr
  ip_protocol       = "-1"
}

resource "aws_lb" "api" {
  name                       = local.n.api_load_balancer
  internal                   = true
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.api.id]
  subnets                    = var.public_subnet_ids
  drop_invalid_header_fields = true
  enable_deletion_protection = var.deletion_protection
  tags                       = local.tags
}

resource "aws_lb_target_group" "api" {
  name                 = local.n.api_target_group
  port                 = 8000
  protocol             = "HTTP"
  target_type          = "ip"
  vpc_id               = var.vpc_id
  deregistration_delay = 15
  health_check {
    path                = "/healthz"
    matcher             = "200"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    interval            = 15
  }
  tags = local.tags
}

resource "aws_lb_listener" "api" {
  load_balancer_arn = aws_lb.api.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate_validation.api.certificate_arn
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }
}

resource "aws_route53_record" "api" {
  zone_id = var.zone_id
  name    = var.api_host_name
  type    = "A"
  alias {
    name                   = var.alias_target_override != null ? var.alias_target_override.dns_name : (var.api_public ? aws_lb.main.dns_name : aws_lb.api.dns_name)
    zone_id                = var.alias_target_override != null ? var.alias_target_override.zone_id : (var.api_public ? aws_lb.main.zone_id : aws_lb.api.zone_id)
    evaluate_target_health = false
  }
}

# Optionally publish the API on the public load balancer as well, for clients outside the
# network (operators, native apps, automation). It stays TLS-only and accepts only Entra tokens;
# the internal load balancer keeps serving in-VPC callers.
resource "aws_lb_target_group" "api_public" {
  count                = var.api_public ? 1 : 0
  name                 = local.n.api_public_target_group
  port                 = 8000
  protocol             = "HTTP"
  target_type          = "ip"
  vpc_id               = var.vpc_id
  deregistration_delay = 15
  health_check {
    path                = "/healthz"
    matcher             = "200"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    interval            = 15
  }
  tags = local.tags
}

resource "aws_lb_listener_certificate" "api_public" {
  count           = var.api_public ? 1 : 0
  listener_arn    = aws_lb_listener.https.arn
  certificate_arn = aws_acm_certificate_validation.api.certificate_arn
}

resource "aws_lb_listener_rule" "api_public" {
  count        = var.api_public ? 1 : 0
  listener_arn = aws_lb_listener.https.arn
  priority     = 10
  condition {
    host_header {
      values = [var.api_host_name]
    }
  }
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api_public[0].arn
  }
}

# The published API serves no interactive docs or schema to the internet.
resource "aws_lb_listener_rule" "api_public_hide_docs" {
  count        = var.api_public ? 1 : 0
  listener_arn = aws_lb_listener.https.arn
  priority     = 5
  condition {
    host_header {
      values = [var.api_host_name]
    }
  }
  condition {
    path_pattern {
      values = ["/docs*", "/redoc*", "/openapi.json"]
    }
  }
  action {
    type = "fixed-response"
    fixed_response {
      content_type = "application/json"
      message_body = "{\"title\":\"Not Found\",\"status\":404}"
      status_code  = "404"
    }
  }
}

# A web application firewall in front of the public load balancer: AWS managed rules for common
# attacks, known bad inputs and IP reputation, plus a per-address rate limit. It starts in
# "count" mode, which logs what it would block without blocking, so false positives (large import
# bodies, for one) can be excluded before switching to "block".
resource "aws_wafv2_web_acl" "main" {
  count       = var.waf_mode == "off" ? 0 : 1
  name        = local.n.waf_acl
  description = "${var.name} public load balancer"
  scope       = "REGIONAL"

  default_action {
    allow {}
  }

  dynamic "rule" {
    for_each = {
      AWSManagedRulesCommonRuleSet          = 10
      AWSManagedRulesKnownBadInputsRuleSet  = 20
      AWSManagedRulesAmazonIpReputationList = 30
    }
    content {
      name     = rule.key
      priority = rule.value
      override_action {
        dynamic "count" {
          for_each = var.waf_mode == "count" ? [1] : []
          content {}
        }
        dynamic "none" {
          for_each = var.waf_mode == "block" ? [1] : []
          content {}
        }
      }
      statement {
        managed_rule_group_statement {
          vendor_name = "AWS"
          name        = rule.key
          dynamic "rule_action_override" {
            for_each = rule.key == "AWSManagedRulesCommonRuleSet" ? ["SizeRestrictions_BODY"] : []
            content {
              name = rule_action_override.value
              action_to_use {
                count {}
              }
            }
          }
        }
      }
      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = "${local.n.waf_rule_metric_prefix}-${rule.key}"
        sampled_requests_enabled   = true
      }
    }
  }

  rule {
    name     = "rate-limit-per-address"
    priority = 40
    action {
      dynamic "count" {
        for_each = var.waf_mode == "count" ? [1] : []
        content {}
      }
      dynamic "block" {
        for_each = var.waf_mode == "block" ? [1] : []
        content {}
      }
    }
    statement {
      rate_based_statement {
        limit              = var.waf_rate_limit
        aggregate_key_type = "IP"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = local.n.waf_rate_limit_metric
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = local.n.waf_metric
    sampled_requests_enabled   = true
  }

  tags = local.tags
}

resource "aws_wafv2_web_acl_association" "main" {
  count        = var.waf_mode == "off" ? 0 : 1
  resource_arn = aws_lb.main.arn
  web_acl_arn  = aws_wafv2_web_acl.main[0].arn
}

# WAF requires log group names that start with aws-waf-logs-.
resource "aws_cloudwatch_log_group" "waf" {
  count             = var.waf_mode == "off" ? 0 : 1
  name              = local.n.waf_log_group
  retention_in_days = 90
  tags              = local.tags
}

resource "aws_wafv2_web_acl_logging_configuration" "main" {
  count                   = var.waf_mode == "off" ? 0 : 1
  resource_arn            = aws_wafv2_web_acl.main[0].arn
  log_destination_configs = [aws_cloudwatch_log_group.waf[0].arn]
  redacted_fields {
    single_header {
      name = "authorization"
    }
  }
  redacted_fields {
    single_header {
      name = "cookie"
    }
  }
  # The API reads its key from this header, so it never reaches the logs.
  redacted_fields {
    single_header {
      name = "x-api-key"
    }
  }
}

# More names for the same web app. The app picks the view from the Host header, so every extra
# name lands on the default action, which forwards to the web service, and the firewall already
# covers the whole load balancer. Each name gets its own certificate, attached to the listener
# beside the main one, so adding or removing a name never touches the main certificate.
locals {
  extra_hosts_in_zone  = { for h in var.extra_host_names : h.name => h if h.zone_id != null }
  extra_hosts_external = { for h in var.extra_host_names : h.name => h if h.zone_id == null }
  extra_hosts_attached = { for h in var.extra_host_names : h.name => h if h.zone_id != null || h.validated }
}

resource "aws_acm_certificate" "extra" {
  for_each          = { for h in var.extra_host_names : h.name => h }
  domain_name       = each.key
  validation_method = "DNS"
  tags              = local.tags
  lifecycle {
    create_before_destroy = true
  }
}

# Names in a zone this deployment manages: validate and point them at the load balancer here.
resource "aws_route53_record" "extra_validation" {
  for_each = local.extra_hosts_in_zone
  zone_id  = each.value.zone_id
  name     = one(aws_acm_certificate.extra[each.key].domain_validation_options).resource_record_name
  type     = one(aws_acm_certificate.extra[each.key].domain_validation_options).resource_record_type
  records  = [one(aws_acm_certificate.extra[each.key].domain_validation_options).resource_record_value]
  ttl      = 300
}

resource "aws_route53_record" "extra" {
  for_each = local.extra_hosts_in_zone
  zone_id  = each.value.zone_id
  name     = each.key
  type     = "A"
  alias {
    name                   = var.alias_target_override == null ? aws_lb.main.dns_name : var.alias_target_override.dns_name
    zone_id                = var.alias_target_override == null ? aws_lb.main.zone_id : var.alias_target_override.zone_id
    evaluate_target_health = false
  }
}

# Names in DNS someone else runs get no validation wait until the caller says the records exist,
# so an apply never blocks on a change outside this deployment's control.
resource "aws_acm_certificate_validation" "extra" {
  for_each                = local.extra_hosts_attached
  certificate_arn         = aws_acm_certificate.extra[each.key].arn
  validation_record_fqdns = each.value.zone_id != null ? [aws_route53_record.extra_validation[each.key].fqdn] : null
}

resource "aws_lb_listener_certificate" "extra" {
  for_each        = local.extra_hosts_attached
  listener_arn    = aws_lb_listener.https.arn
  certificate_arn = aws_acm_certificate_validation.extra[each.key].certificate_arn
}
