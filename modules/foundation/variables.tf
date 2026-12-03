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
