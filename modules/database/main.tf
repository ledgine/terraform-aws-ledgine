terraform {
  required_version = ">= 1.9"
  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 6.0" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
  }
}

locals {
  n = {
    security_group      = coalesce(var.names.security_group, "${var.name}-database")
    subnet_group        = coalesce(var.names.subnet_group, var.name)
    parameter_group     = coalesce(var.names.parameter_group, "${var.name}-pg16")
    final_snapshot      = coalesce(var.names.final_snapshot, "${var.name}-final")
    database_url_secret = coalesce(var.names.database_url_secret, "/${var.name}/database-url")
  }
  tags = merge(var.tags, { app = var.app_tag })
}

# The database accepts connections only through rules the service adds against this group.
resource "aws_security_group" "database" {
  name        = local.n.security_group
  description = "${var.name} PostgreSQL"
  vpc_id      = var.vpc_id
  tags        = merge(local.tags, { Name = local.n.security_group })
}

resource "aws_db_subnet_group" "main" {
  name       = local.n.subnet_group
  subnet_ids = var.subnet_ids
  tags       = local.tags
}

resource "aws_db_parameter_group" "main" {
  name   = local.n.parameter_group
  family = "postgres16"
  parameter {
    name         = "rds.force_ssl"
    value        = "1"
    apply_method = "pending-reboot"
  }
  tags = local.tags
}

resource "random_password" "database" {
  length  = 40
  special = false
}

resource "aws_db_instance" "main" {
  identifier                          = var.database_identifier == null ? var.name : var.database_identifier
  engine                              = "postgres"
  engine_version                      = var.engine_version
  instance_class                      = var.instance_class
  allocated_storage                   = var.allocated_storage
  max_allocated_storage               = var.max_allocated_storage
  storage_type                        = "gp3"
  storage_encrypted                   = true
  kms_key_id                          = var.kms_key_arn
  db_name                             = var.database_name
  username                            = var.database_username
  password                            = random_password.database.result
  db_subnet_group_name                = aws_db_subnet_group.main.name
  parameter_group_name                = aws_db_parameter_group.main.name
  vpc_security_group_ids              = [aws_security_group.database.id]
  publicly_accessible                 = false
  multi_az                            = var.multi_az
  iam_database_authentication_enabled = var.iam_authentication ? true : null
  backup_retention_period             = var.backup_retention_days
  copy_tags_to_snapshot               = true
  deletion_protection                 = var.deletion_protection
  skip_final_snapshot                 = false
  final_snapshot_identifier           = local.n.final_snapshot
  auto_minor_version_upgrade          = true
  enabled_cloudwatch_logs_exports     = ["postgresql"]
  tags                                = local.tags
}

# The API reads its connection string from here. ssl=require matches rds.force_ssl.
# After an in-place identifier change, refresh and plan this secret version once the new
# endpoint is available. A running consumer that loaded the prior value needs a restart.
resource "aws_secretsmanager_secret" "database_url" {
  name       = local.n.database_url_secret
  kms_key_id = var.kms_key_arn
  tags       = local.tags
}

resource "aws_secretsmanager_secret_version" "database_url" {
  secret_id     = aws_secretsmanager_secret.database_url.id
  secret_string = "postgresql+asyncpg://${var.database_username}:${random_password.database.result}@${aws_db_instance.main.address}:${aws_db_instance.main.port}/${var.database_name}?ssl=require"
}
