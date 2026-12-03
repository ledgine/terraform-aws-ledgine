variable "name" { type = string }
variable "app_tag" {
  type    = string
  default = "cellarum"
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
