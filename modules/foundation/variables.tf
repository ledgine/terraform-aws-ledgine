variable "name" {
  description = "Prefix for every resource name, such as ledgine. Existing deployments keep their current prefix, because changing it renames and replaces resources."
  type        = string
}

variable "app_tag" {
  description = "Value of the app tag on every resource."
  type        = string
  default     = "cellarum"
}

variable "vpc_cidr" {
  description = "A dedicated /16 for this deployment."
  type        = string
  validation {
    condition     = can(cidrnetmask(var.vpc_cidr)) && split("/", var.vpc_cidr)[1] == "16"
    error_message = "Provide a dedicated IPv4 /16."
  }
}

variable "zone_name" {
  description = "DNS zone this deployment owns, delegated from its parent. Empty to skip."
  type        = string
  default     = ""
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "repositories" {
  description = "Image repositories to create under <name>/."
  type        = list(string)
  default     = ["api", "web"]
}

variable "keep_tagged_images" {
  description = <<-EOT
    Keep every tagged image and expire only untagged ones, after 30 days. The default keeps the
    newest 30 images of each repository, in use or not, so a scheduled task that names an older
    image stops starting once that image expires. Set this when tasks pin images by digest and
    are not all moved on each release.
  EOT
  type        = bool
  default     = false
}

variable "names" {
  description = <<-EOT
    Per-resource names for the foundation module: kms_alias (including the alias/ prefix), vpc, internet_gateway, public_subnet_prefix, private_subnet_prefix, public_route_table, private_route_table and ecr_prefix. The Name tags use these names.
    Every field is optional. A field left unset keeps the name derived from the name
    input, so an existing caller plans no change. Most of these names cannot change in
    place: setting one on a live resource replaces it.
  EOT
  type = object({
    kms_alias             = optional(string)
    vpc                   = optional(string)
    internet_gateway      = optional(string)
    public_subnet_prefix  = optional(string)
    private_subnet_prefix = optional(string)
    public_route_table    = optional(string)
    private_route_table   = optional(string)
    ecr_prefix            = optional(string)
  })
  default = {}

  validation {
    condition = alltrue([
      for n in [
        var.names.kms_alias,
        var.names.vpc,
        var.names.internet_gateway,
        var.names.public_subnet_prefix,
        var.names.private_subnet_prefix,
        var.names.public_route_table,
        var.names.private_route_table,
        var.names.ecr_prefix,
      ] : n == null ? true : can(regex("^[A-Za-z0-9/_.:-]+$", n))
    ])
    error_message = "A name override must be non-empty and use only letters, digits and / _ . : -."
  }
}
