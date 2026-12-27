terraform {
  required_version = ">= 1.9"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  n = {
    kms_alias             = coalesce(var.names.kms_alias, "alias/${var.name}")
    vpc                   = coalesce(var.names.vpc, var.name)
    internet_gateway      = coalesce(var.names.internet_gateway, var.name)
    public_subnet_prefix  = coalesce(var.names.public_subnet_prefix, "${var.name}-public")
    private_subnet_prefix = coalesce(var.names.private_subnet_prefix, "${var.name}-private")
    public_route_table    = coalesce(var.names.public_route_table, "${var.name}-public")
    private_route_table   = coalesce(var.names.private_route_table, "${var.name}-private")
    ecr_prefix            = coalesce(var.names.ecr_prefix, var.name)
  }
  azs  = slice(data.aws_availability_zones.available.names, 0, 2)
  tags = merge(var.tags, { app = var.app_tag })
}

# One key for this deployment's data at rest: database, secrets, images.
resource "aws_kms_key" "main" {
  description         = "${var.name} data at rest"
  enable_key_rotation = true
  tags                = local.tags
}

resource "aws_kms_alias" "main" {
  name          = local.n.kms_alias
  target_key_id = aws_kms_key.main.key_id
}

# Public subnets hold the load balancer and the tasks, which take public addresses so the
# deployment needs no NAT gateway. Tasks accept traffic only from the load balancer and each
# other. Private subnets hold the database and have no route out.
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = merge(local.tags, { Name = local.n.vpc })
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags   = merge(local.tags, { Name = local.n.internet_gateway })
}

resource "aws_subnet" "public" {
  count                   = 2
  vpc_id                  = aws_vpc.main.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 4, count.index)
  availability_zone       = local.azs[count.index]
  map_public_ip_on_launch = false
  tags                    = merge(local.tags, { Name = "${local.n.public_subnet_prefix}-${count.index}", tier = "public" })
}

resource "aws_subnet" "private" {
  count             = 2
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 4, count.index + 8)
  availability_zone = local.azs[count.index]
  tags              = merge(local.tags, { Name = "${local.n.private_subnet_prefix}-${count.index}", tier = "private" })
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
  tags = merge(local.tags, { Name = local.n.public_route_table })
}

resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
  tags   = merge(local.tags, { Name = local.n.private_route_table })
}

resource "aws_route_table_association" "private" {
  count          = 2
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}

resource "aws_ecr_repository" "image" {
  for_each             = toset(var.repositories)
  name                 = "${local.n.ecr_prefix}/${each.key}"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = false
  encryption_configuration {
    encryption_type = "KMS"
    kms_key         = aws_kms_key.main.arn
  }
  image_scanning_configuration {
    scan_on_push = true
  }
  tags = local.tags
}

resource "aws_ecr_lifecycle_policy" "image" {
  for_each   = aws_ecr_repository.image
  repository = each.value.name
  # The count rule expires by age alone, so it can remove an image a task still names.
  policy = var.keep_tagged_images ? jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Expire untagged images after 30 days"
      selection    = { tagStatus = "untagged", countType = "sinceImagePushed", countUnit = "days", countNumber = 30 }
      action       = { type = "expire" }
    }]
    }) : jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the last 30 images"
      selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 30 }
      action       = { type = "expire" }
    }]
  })
}

# The deployment's own delegated zone, so moving it is a name-server change in the parent.
resource "aws_route53_zone" "main" {
  count   = var.zone_name == "" ? 0 : 1
  name    = var.zone_name
  comment = "${var.name}, delegated from the parent zone"
  tags    = local.tags
  lifecycle {
    prevent_destroy = true
  }
}
