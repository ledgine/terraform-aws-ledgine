output "cluster_arn" { value = aws_ecs_cluster.main.arn }
output "tasks_security_group_id" { value = aws_security_group.tasks.id }
output "api_url" { value = "http://${local.api_host}:8000" }
output "task_execution_role_arn" { value = aws_iam_role.execution.arn }
