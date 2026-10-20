output "security_group_id" { value = aws_security_group.alb.id }
output "web_target_group_arn" { value = aws_lb_target_group.web.arn }
output "web_url" { value = "https://${var.host_name}" }
output "api_security_group_id" { value = aws_security_group.api.id }
output "api_target_group_arn" { value = aws_lb_target_group.api.arn }
output "api_url" { value = "https://${var.api_host_name}" }
output "api_public_target_group_arn" { value = try(aws_lb_target_group.api_public[0].arn, null) }
output "web_urls" {
  description = "Every address the web app answers on: host_name first, then each extra host name."
  value       = concat(["https://${var.host_name}"], [for h in var.extra_host_names : "https://${h.name}"])
}
output "external_dns_records" {
  description = "For each extra host name outside a managed zone, the records to create in its DNS: one to validate the certificate and one to point the name at the load balancer."
  value = {
    for name, h in local.extra_hosts_external : name => {
      validated = h.validated
      validation = {
        name  = one(aws_acm_certificate.extra[name].domain_validation_options).resource_record_name
        type  = one(aws_acm_certificate.extra[name].domain_validation_options).resource_record_type
        value = one(aws_acm_certificate.extra[name].domain_validation_options).resource_record_value
      }
      host = {
        name  = name
        type  = "CNAME"
        value = aws_lb.main.dns_name
      }
    }
  }
}
