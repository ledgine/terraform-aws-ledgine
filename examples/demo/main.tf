# A public, read-only demonstration of Ledgine on AWS: fictional sample data, every write
# refused, visitors enter without signing in. Nothing here is applied by this repository; a
# consumer copies it into their own root with their own providers and state.
#
# Cost shape: one small RDS instance, one API task and one web task on Fargate, one load
# balancer, one KMS key, a Route 53 zone for the demo name. Run `terraform plan` and check the
# AWS pricing calculator for your region before applying.

terraform {
  required_version = ">= 1.6"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

variable "region" {
  type    = string
  default = "ca-central-1"
}

variable "name" {
  type    = string
  default = "ledgine-demo"
}

variable "zone_name" {
  description = "The demo's own DNS zone, such as demo.example.org. Delegate it from the parent zone with NS records."
  type        = string
}

variable "api_image" { type = string }
variable "web_image" { type = string }

variable "demo_api_key_secret_arn" {
  description = "Secrets Manager secret holding the demo's API key (the same key the API creates at startup as its bootstrap key). The web app signs visitors in with it."
  type        = string
}

variable "bootstrap_api_key_secret_arn" {
  description = "Secrets Manager secret holding that key for the API's BOOTSTRAP_API_KEY. It may be the same secret as demo_api_key_secret_arn."
  type        = string
}

variable "web_client_secret_arn" {
  description = "A Secrets Manager secret the service module requires for its Entra client secret. The demo does not use Entra; point this at any placeholder secret."
  type        = string
}

provider "aws" {
  region = var.region
}

module "foundation" {
  source    = "../../modules/foundation"
  name      = var.name
  app_tag   = "ledgine"
  vpc_cidr  = "10.60.0.0/16"
  zone_name = var.zone_name
}

module "database" {
  source              = "../../modules/database"
  name                = var.name
  app_tag             = "ledgine"
  database_name       = "ledgine"
  database_username   = "ledgine"
  vpc_id              = module.foundation.vpc_id
  subnet_ids          = module.foundation.private_subnet_ids
  kms_key_arn         = module.foundation.kms_key_arn
  instance_class      = "db.t4g.micro"
  allocated_storage   = 20
  multi_az            = false
  deletion_protection = false
}

module "edge" {
  source              = "../../modules/edge"
  name                = var.name
  app_tag             = "ledgine"
  host_name           = var.zone_name
  api_host_name       = "api.${var.zone_name}"
  zone_id             = module.foundation.zone_id
  vpc_id              = module.foundation.vpc_id
  vpc_cidr            = "10.60.0.0/16"
  public_subnet_ids   = module.foundation.public_subnet_ids
  deletion_protection = false
  waf_mode            = "block"
}

module "service" {
  source                     = "../../modules/service"
  name                       = var.name
  app_tag                    = "ledgine"
  vpc_id                     = module.foundation.vpc_id
  subnet_ids                 = module.foundation.private_subnet_ids
  alb_security_group_id      = module.edge.security_group_id
  api_alb_security_group_id  = module.edge.api_security_group_id
  web_target_group_arn       = module.edge.web_target_group_arn
  api_target_group_arn       = module.edge.api_target_group_arn
  database_security_group_id = module.database.security_group_id
  database_url_secret_arn    = module.database.database_url_secret_arn
  kms_key_arn                = module.foundation.kms_key_arn
  api_image                  = var.api_image
  web_image                  = var.web_image
  web_url                    = module.edge.web_url
  api_url                    = module.edge.api_url
  tenant_id                  = "00000000-0000-0000-0000-000000000000"
  api_client_id              = "00000000-0000-0000-0000-000000000000"
  web_client_id              = "00000000-0000-0000-0000-000000000000"
  web_client_secret_arn      = var.web_client_secret_arn
  admin_role                 = "Ledgine.Admin"
  environment_label          = "demo"
  api_count                  = 1
  web_count                  = 1

  api_environment = {
    READ_ONLY            = "true"
    SEED_DEMO            = "true"
    API_KEY_AUTH_ENABLED = "true"
  }
  api_secrets = {
    BOOTSTRAP_API_KEY = var.bootstrap_api_key_secret_arn
  }
  web_secrets = {
    LEDGINE_DEMO_API_KEY = var.demo_api_key_secret_arn
  }
}

output "name_servers" {
  description = "Create these as NS records for the demo name in the parent zone (for example in Cloudflare)."
  value       = module.foundation.zone_name_servers
}
