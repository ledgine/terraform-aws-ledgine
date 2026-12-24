output "security_group_id" { value = aws_security_group.database.id }
output "database_url_secret_arn" { value = aws_secretsmanager_secret.database_url.arn }
output "address" { value = aws_db_instance.main.address }
output "resource_id" {
  description = "The instance's resource id, which rds-db:connect policies name."
  value       = aws_db_instance.main.resource_id
}
