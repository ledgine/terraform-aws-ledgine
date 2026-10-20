output "security_group_id" { value = aws_security_group.alb.id }
output "web_target_group_arn" { value = aws_lb_target_group.web.arn }
output "web_url" { value = "https://${var.host_name}" }
output "api_security_group_id" { value = aws_security_group.api.id }
output "api_target_group_arn" { value = aws_lb_target_group.api.arn }
output "api_url" { value = "https://${var.api_host_name}" }
output "api_public_target_group_arn" { value = try(aws_lb_target_group.api_public[0].arn, null) }
