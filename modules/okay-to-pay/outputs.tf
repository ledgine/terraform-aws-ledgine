output "task_role_arns" {
  description = "The roles to name as signers: send on the mail issuer, cards on the Teams issuer."
  value       = { for k, role in aws_iam_role.task : k => role.arn }
}
output "alerts_topic_arn" { value = aws_sns_topic.alerts.arn }
output "log_group_name" { value = aws_cloudwatch_log_group.main.name }
output "schedule_states" { value = { for k, s in aws_scheduler_schedule.main : k => s.state } }
