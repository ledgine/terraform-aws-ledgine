variable "name" { type = string }
variable "app_tag" {
  type    = string
  default = "cellarum"
}
variable "database_identifier" {
  description = "RDS instance identifier. Defaults to name. Setting it separately keeps the existing resource names, database name, and master username independent of the instance identifier."
  type        = string
  default     = null

  validation {
    condition = var.database_identifier == null ? true : (
      can(regex("^[a-z]([a-z0-9-]{0,61}[a-z0-9])?$", var.database_identifier)) &&
      !can(regex("--", var.database_identifier))
    )
    error_message = "The RDS identifier must use lowercase letters, digits or single hyphens, start with a letter, and end with a letter or digit."
  }
}

variable "database_name" {
  description = "Name of the initial database. Changing it on an existing instance replaces the instance, so the default stays as it was before the rename to Ledgine. New installs can set ledgine."
  type        = string
  default     = "cellarum"
}

variable "database_username" {
  description = "Master user name. Changing it on an existing instance replaces the instance, so the default stays as it was before the rename to Ledgine. New installs can set ledgine."
  type        = string
  default     = "cellarum"
}

variable "vpc_id" { type = string }
variable "subnet_ids" {
  description = "Private subnets with no route out."
  type        = list(string)
}
variable "kms_key_arn" { type = string }
variable "engine_version" {
  type    = string
  default = "16"
}
variable "instance_class" {
  type    = string
  default = "db.t4g.micro"
}
variable "allocated_storage" {
  type    = number
  default = 20
}
variable "max_allocated_storage" {
  type    = number
  default = 100
}
variable "multi_az" {
  type    = bool
  default = false
}
variable "backup_retention_days" {
  type    = number
  default = 14
}
variable "deletion_protection" {
  type    = bool
  default = true
}
variable "tags" {
  type    = map(string)
  default = {}
}

variable "names" {
  description = <<-EOT
    Per-resource names for the database module: security_group, subnet_group, parameter_group, final_snapshot and database_url_secret. The instance identifier has its own input, database_identifier.
    Every field is optional. A field left unset keeps the name derived from the name
    input, so an existing caller plans no change. Most of these names cannot change in
    place: setting one on a live resource replaces it.
  EOT
  type = object({
    security_group      = optional(string)
    subnet_group        = optional(string)
    parameter_group     = optional(string)
    final_snapshot      = optional(string)
    database_url_secret = optional(string)
  })
  default = {}

  validation {
    condition = alltrue([
      for n in [
        var.names.security_group,
        var.names.subnet_group,
        var.names.parameter_group,
        var.names.final_snapshot,
        var.names.database_url_secret,
      ] : n == null ? true : can(regex("^[A-Za-z0-9/_.:-]+$", n))
    ])
    error_message = "A name override must be non-empty and use only letters, digits and / _ . : -."
  }
}

variable "iam_authentication" {
  description = "Also accept sign-ins with an IAM token, for database users that hold rds_iam. Password sign-ins go on working. False leaves the instance as it is."
  type        = bool
  default     = false
}
