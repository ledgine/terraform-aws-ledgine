terraform {
  required_version = ">= 1.9"
  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 6.0" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
  }
}

data "aws_region" "current" {}
data "aws_partition" "current" {}
data "aws_caller_identity" "current" {}

locals {
  n = {
    cluster              = coalesce(var.names.cluster, var.name)
    log_group_prefix     = coalesce(var.names.log_group_prefix, "/${var.name}")
    tasks_security_group = coalesce(var.names.tasks_security_group, "${var.name}-tasks")
    session_secret       = coalesce(var.names.session_secret, "/${var.name}/web-session-secret")
    execution_role       = coalesce(var.names.execution_role, "${var.name}-task-execution")
    api_execution_role   = coalesce(var.names.api_execution_role, "${var.name}-api-task-execution")
    task_role            = coalesce(var.names.task_role, "${var.name}-task")
    api_task_role        = coalesce(var.names.api_task_role, "${var.name}-api-task")
    api_family           = coalesce(var.names.api_family, "${var.name}-api")
    web_family           = coalesce(var.names.web_family, "${var.name}-web")
  }
  tags   = merge(var.tags, { app = var.app_tag })
  issuer = "https://login.microsoftonline.com/${var.tenant_id}/v2.0"
  web_settings = {
    DEV_LOGIN   = "false"
    API_SCOPE   = "api://${var.api_client_id}/access_as_user"
    ENVIRONMENT = var.environment_label
    TIME_ZONE   = var.time_zone
  }
  # The API's own cloud identity instead of a database password.
  database_environment = var.database_iam == null ? {} : {
    DATABASE_AUTH        = "aws"
    DATABASE_AUTH_REGION = data.aws_region.current.region
    DATABASE_ROLE        = var.database_iam.owner_role
    DATABASE_URL         = "postgresql+asyncpg://${urlencode(var.database_iam.user)}@${var.database_iam.address}:${var.database_iam.port}/${var.database_iam.database}"
  }
  # A statement signed in KMS instead of a client secret.
  assertion_environment = var.web_sign_in_assertion == null ? {} : {
    AUTH_OIDC_ASSERTION          = "aws"
    AUTH_OIDC_ASSERTION_ISSUER   = var.web_sign_in_assertion.issuer
    AUTH_OIDC_ASSERTION_KEY_ARN  = var.web_sign_in_assertion.key_arn
    AUTH_OIDC_ASSERTION_SUBJECT  = var.web_sign_in_assertion.subject
    AUTH_OIDC_ASSERTION_AUDIENCE = "api://AzureADTokenExchange"
  }
  log_group = { for k in ["api", "web"] : k => "${local.n.log_group_prefix}/${k}" }
  log_config = { for k, g in local.log_group : k => {
    logDriver = "awslogs"
    options = {
      awslogs-group         = g
      awslogs-region        = data.aws_region.current.region
      awslogs-stream-prefix = k
    }
  } }
}

resource "aws_ecs_cluster" "main" {
  name = local.n.cluster
  setting {
    name  = "containerInsights"
    value = "enabled"
  }
  tags = local.tags
}

resource "aws_ecs_cluster_capacity_providers" "main" {
  cluster_name       = aws_ecs_cluster.main.name
  capacity_providers = ["FARGATE", "FARGATE_SPOT"]
}

resource "aws_cloudwatch_log_group" "service" {
  for_each          = local.log_group
  name              = each.value
  retention_in_days = var.log_retention_days
  tags              = local.tags
}

resource "aws_security_group" "tasks" {
  name        = local.n.tasks_security_group
  description = "${var.name} API, web and jobs"
  vpc_id      = var.vpc_id
  tags        = merge(local.tags, { Name = local.n.tasks_security_group })
}

resource "aws_vpc_security_group_ingress_rule" "web_from_alb" {
  security_group_id            = aws_security_group.tasks.id
  referenced_security_group_id = var.alb_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 3000
  to_port                      = 3000
}

resource "aws_vpc_security_group_ingress_rule" "api_from_alb" {
  security_group_id            = aws_security_group.tasks.id
  referenced_security_group_id = var.api_alb_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 8000
  to_port                      = 8000
}

resource "aws_vpc_security_group_ingress_rule" "api_from_public_alb" {
  count                        = var.api_public_target_group_arn == null ? 0 : 1
  security_group_id            = aws_security_group.tasks.id
  referenced_security_group_id = var.alb_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 8000
  to_port                      = 8000
}

resource "aws_vpc_security_group_egress_rule" "tasks_out" {
  security_group_id = aws_security_group.tasks.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "database_from_tasks" {
  security_group_id            = var.database_security_group_id
  referenced_security_group_id = aws_security_group.tasks.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "random_password" "auth" {
  length  = 48
  special = false
  # A new rotation label makes a new session secret. Left null, the secret never changes.
  keepers = var.web_session_secret_rotation == null ? null : { rotation = var.web_session_secret_rotation }
}

resource "aws_secretsmanager_secret" "auth" {
  name       = local.n.session_secret
  kms_key_id = var.kms_key_arn
  tags       = local.tags
}

resource "aws_secretsmanager_secret_version" "auth" {
  secret_id     = aws_secretsmanager_secret.auth.id
  secret_string = random_password.auth.result
}

data "aws_iam_policy_document" "tasks_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "execution" {
  name               = local.n.execution_role
  assume_role_policy = data.aws_iam_policy_document.tasks_assume.json
  tags               = local.tags
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# The shared execution role starts the web task and a deployment's jobs, so it reads only the
# web's secrets. The API has its own execution role below, and the API's secrets (the database
# URL, api_secrets such as the keys for sealed fields) are readable by that role alone.
data "aws_iam_policy_document" "execution_secrets" {
  statement {
    actions = ["secretsmanager:GetSecretValue"]
    resources = concat(
      [aws_secretsmanager_secret.auth.arn],
      var.web_client_secret_arn == null ? [] : [var.web_client_secret_arn],
      values(var.web_secrets),
      # Only while API task revisions from before the API's own execution role may still start,
      # such as a circuit-breaker rollback to a retained revision. Turn it off once every
      # revision a deployment would roll back to uses the API execution role.
      var.shared_execution_reads_database_url ? [var.database_url_secret_arn] : [],
    )
  }
  statement {
    actions   = ["kms:Decrypt"]
    resources = [var.kms_key_arn]
  }
}

resource "aws_iam_role_policy" "execution_secrets" {
  name   = "secrets"
  role   = aws_iam_role.execution.id
  policy = data.aws_iam_policy_document.execution_secrets.json
}

resource "aws_iam_role" "api_execution" {
  name               = local.n.api_execution_role
  assume_role_policy = data.aws_iam_policy_document.tasks_assume.json
  tags               = local.tags
}

resource "aws_iam_role_policy_attachment" "api_execution" {
  role       = aws_iam_role.api_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

data "aws_iam_policy_document" "api_execution_secrets" {
  statement {
    actions   = ["secretsmanager:GetSecretValue"]
    resources = concat([var.database_url_secret_arn], values(var.api_secrets))
  }
  statement {
    actions   = ["kms:Decrypt"]
    resources = [var.kms_key_arn]
  }
}

resource "aws_iam_role_policy" "api_execution_secrets" {
  name   = "secrets"
  role   = aws_iam_role.api_execution.id
  policy = data.aws_iam_policy_document.api_execution_secrets.json
}

# The web's task role. It carries no permissions; with web_sign_in_assertion the issuer's key
# policy names it as a signer.
resource "aws_iam_role" "task" {
  name               = local.n.task_role
  assume_role_policy = data.aws_iam_policy_document.tasks_assume.json
  tags               = local.tags
}

# The API's own task role, so a permission the API needs (such as reading an integration's
# credential) is never shared with the web. Deployments attach policies to it by name.
resource "aws_iam_role" "api_task" {
  name               = local.n.api_task_role
  assume_role_policy = data.aws_iam_policy_document.tasks_assume.json
  tags               = local.tags
}

resource "aws_iam_role_policy" "api_database" {
  count = var.database_iam == null ? 0 : 1
  name  = "database"
  role  = aws_iam_role.api_task.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "rds-db:connect"
      Resource = "arn:${data.aws_partition.current.partition}:rds-db:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:dbuser:${var.database_iam.resource_id}/${var.database_iam.user}"
    }]
  })
}

resource "aws_ecs_task_definition" "api" {
  skip_destroy             = true
  family                   = local.n.api_family
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.api_cpu
  memory                   = var.api_memory
  execution_role_arn       = aws_iam_role.api_execution.arn
  task_role_arn            = aws_iam_role.api_task.arn
  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = var.cpu_architecture
  }
  container_definitions = jsonencode([{
    name         = "api"
    image        = var.api_image
    essential    = true
    portMappings = [{ containerPort = 8000, protocol = "tcp" }]
    secrets = concat(
      var.database_iam == null ? [{ name = "DATABASE_URL", valueFrom = var.database_url_secret_arn }] : [],
      [for k, v in var.api_secrets : { name = k, valueFrom = v }],
    )
    environment = [for k, v in merge({
      OIDC_ISSUER               = local.issuer
      OIDC_AUDIENCE             = var.api_client_id
      OIDC_REQUIRED_ROLES       = jsonencode([var.admin_role])
      OIDC_REQUIRED_SCOPES      = jsonencode(["access_as_user"])
      OIDC_ALLOWED_CLIENT_IDS   = jsonencode(concat([var.web_client_id], var.extra_client_ids))
      OIDC_PLATFORM_ADMIN_ROLES = jsonencode([var.admin_role])
      OIDC_EMAIL_TRUSTED        = "true"
      API_KEY_AUTH_ENABLED      = "false"
    }, local.database_environment, var.api_environment) : { name = k, value = v }]
    healthCheck = {
      command     = ["CMD-SHELL", "python -c \"import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/healthz')\""]
      interval    = 15
      timeout     = 5
      retries     = 3
      startPeriod = 120
    }
    logConfiguration = local.log_config["api"]
  }])
  tags = local.tags
  # A revision starts tasks as soon as the service takes it, so the role it names must already
  # be able to pull the image and read the API's secrets.
  depends_on = [
    aws_iam_role_policy_attachment.api_execution,
    aws_iam_role_policy.api_execution_secrets,
    aws_iam_role_policy.api_database,
  ]
}

resource "aws_ecs_task_definition" "web" {
  skip_destroy             = true
  family                   = local.n.web_family
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.web_cpu
  memory                   = var.web_memory
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn
  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = var.cpu_architecture
  }
  container_definitions = jsonencode([{
    name         = "web"
    image        = var.web_image
    essential    = true
    portMappings = [{ containerPort = 3000, protocol = "tcp" }]
    secrets = concat(
      [{ name = "AUTH_SECRET", valueFrom = aws_secretsmanager_secret.auth.arn }],
      var.web_client_secret_arn == null ? [] : [{ name = "AUTH_MICROSOFT_ENTRA_ID_SECRET", valueFrom = var.web_client_secret_arn }],
    [for name, arn in var.web_secrets : { name = name, valueFrom = arn }])
    # Sign-in follows the host (web_sign_in_follows_host): WEB_URL names the deployment's own
    # address and AUTH_URL is left unset; otherwise AUTH_URL pins sign-in to web_url.
    environment = [for name, value in merge(
      var.web_sign_in_follows_host ? { WEB_URL = var.web_url } : { AUTH_URL = var.web_url },
      {
        API_URL                        = var.api_url
        AUTH_TRUST_HOST                = "true"
        AUTH_MICROSOFT_ENTRA_ID_ID     = var.web_client_id
        AUTH_MICROSOFT_ENTRA_ID_ISSUER = local.issuer
      },
      { for key, value in local.web_settings : "LEDGINE_${key}" => value },
      var.web_legacy_environment_names ? { for key, value in local.web_settings : "CELLARUM_${key}" => value } : {},
      local.assertion_environment,
      var.web_environment,
    ) : { name = name, value = value }]
    logConfiguration = local.log_config["web"]
  }])
  tags = local.tags
}

resource "aws_ecs_service" "api" {
  name                   = "api"
  cluster                = aws_ecs_cluster.main.id
  task_definition        = aws_ecs_task_definition.api.arn
  desired_count          = var.api_count
  launch_type            = "FARGATE"
  enable_execute_command = false
  network_configuration {
    subnets          = var.subnet_ids
    security_groups  = [aws_security_group.tasks.id]
    assign_public_ip = true
  }
  health_check_grace_period_seconds = 120
  load_balancer {
    target_group_arn = var.api_target_group_arn
    container_name   = "api"
    container_port   = 8000
  }
  dynamic "load_balancer" {
    for_each = var.api_public_target_group_arn == null ? [] : [var.api_public_target_group_arn]
    content {
      target_group_arn = load_balancer.value
      container_name   = "api"
      container_port   = 8000
    }
  }
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  tags = local.tags
}

resource "aws_ecs_service" "web" {
  name                              = "web"
  cluster                           = aws_ecs_cluster.main.id
  task_definition                   = aws_ecs_task_definition.web.arn
  desired_count                     = var.web_count
  launch_type                       = "FARGATE"
  health_check_grace_period_seconds = 60
  network_configuration {
    subnets          = var.subnet_ids
    security_groups  = [aws_security_group.tasks.id]
    assign_public_ip = true
  }
  load_balancer {
    target_group_arn = var.web_target_group_arn
    container_name   = "web"
    container_port   = 3000
  }
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  # Web tasks read AUTH_SECRET when they start, so a rotation redeploys them, after the new
  # value is written. Every session signed with the old secret ends.
  force_new_deployment = var.web_session_secret_rotation != null
  # A rotation waits for the redeploy, so an apply whose web tasks never start on the new secret
  # fails instead of finishing on a rolled-back deployment.
  wait_for_steady_state = var.web_session_secret_rotation != null
  triggers              = var.web_session_secret_rotation == null ? {} : { web_session_secret_rotation = var.web_session_secret_rotation }
  tags                  = local.tags
  depends_on            = [aws_ecs_service.api, aws_secretsmanager_secret_version.auth]
}
