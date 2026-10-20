output "security_group_id" { value = aws_security_group.database.id }
output "database_url_secret_arn" { value = aws_secretsmanager_secret.database_url.arn }
output "address" { value = aws_db_instance.main.address }
