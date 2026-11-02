output "cluster_arn" { value = aws_ecs_cluster.main.arn }
output "tasks_security_group_id" { value = aws_security_group.tasks.id }
output "task_execution_role_arn" { value = aws_iam_role.execution.arn }
output "api_task_execution_role_arn" { value = aws_iam_role.api_execution.arn }
output "api_task_role_name" { value = aws_iam_role.api_task.name }
