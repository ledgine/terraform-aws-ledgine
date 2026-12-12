variable "name" { type = string }
variable "app_tag" {
  type    = string
  default = "cellarum"
}
variable "host_name" {
  description = "The web app's name, such as ledgine.example.org."
  type        = string
}
variable "zone_id" { type = string }
variable "vpc_id" { type = string }
variable "vpc_cidr" { type = string }
variable "public_subnet_ids" { type = list(string) }
variable "allowed_cidrs" {
  description = "Networks that may reach the web app."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}
variable "deletion_protection" {
  type    = bool
  default = true
}
variable "tags" {
  type    = map(string)
  default = {}
}
variable "api_host_name" {
  description = "The API's name, resolving to the internal load balancer, such as api.ledgine.example.org."
  type        = string
}
variable "api_public" {
  description = "Also serve the API on the public load balancer, so clients outside the network can reach it."
  type        = bool
  default     = false
}
variable "waf_mode" {
  description = "Web application firewall: off, count (log only) or block."
  type        = string
  default     = "off"
  validation {
    condition     = contains(["off", "count", "block"], var.waf_mode)
    error_message = "Use off, count or block."
  }
}
variable "waf_rate_limit" {
  description = "Requests per address per 5 minutes before the rate rule fires."
  type        = number
  default     = 2000
}
variable "extra_host_names" {
  description = <<-EOT
    More names that serve the same web app, such as a storefront that opens a narrower view. Each
    one routes to the web service exactly as host_name does, behind the same firewall. Set zone_id
    to a Route 53 zone this deployment manages and the certificate and records are created for
    you. Leave zone_id unset for a name in DNS someone else runs: the module requests its
    certificate and lists the records to create in external_dns_records, and once those records
    exist and the certificate is issued, set validated = true to attach it to the listener.
  EOT
  type = list(object({
    name      = string
    zone_id   = optional(string)
    validated = optional(bool, false)
  }))
  default  = []
  nullable = false

  validation {
    condition = alltrue([
      for h in var.extra_host_names :
      can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z][a-z0-9-]{0,61}[a-z0-9]$", h.name)) && length(h.name) <= 253
    ])
    error_message = "Each extra host name must be a lowercase DNS name, such as shop.example.org."
  }
  validation {
    condition     = length(distinct([for h in var.extra_host_names : h.name])) == length(var.extra_host_names)
    error_message = "Extra host names must be unique."
  }
  validation {
    condition     = alltrue([for h in var.extra_host_names : !contains([var.host_name, var.api_host_name], h.name)])
    error_message = "An extra host name cannot repeat host_name or api_host_name."
  }
}

variable "names" {
  description = <<-EOT
    Per-resource names for the edge module: alb_security_group, load_balancer, web_target_group, api_security_group, api_load_balancer, api_target_group, api_public_target_group, waf_acl, waf_metric, waf_rule_metric_prefix, waf_rate_limit_metric and waf_log_group. Security group and load balancer descriptions keep the name input, because a changed description replaces the group. A WAF log group name must start with aws-waf-logs-.
    Every field is optional. A field left unset keeps the name derived from the name
    input, so an existing caller plans no change. Most of these names cannot change in
    place: setting one on a live resource replaces it.
  EOT
  type = object({
    alb_security_group      = optional(string)
    load_balancer           = optional(string)
    web_target_group        = optional(string)
    api_security_group      = optional(string)
    api_load_balancer       = optional(string)
    api_target_group        = optional(string)
    api_public_target_group = optional(string)
    waf_acl                 = optional(string)
    waf_metric              = optional(string)
    waf_rule_metric_prefix  = optional(string)
    waf_rate_limit_metric   = optional(string)
    waf_log_group           = optional(string)
  })
  default = {}

  validation {
    condition = alltrue([
      for n in [
        var.names.alb_security_group,
        var.names.load_balancer,
        var.names.web_target_group,
        var.names.api_security_group,
        var.names.api_load_balancer,
        var.names.api_target_group,
        var.names.api_public_target_group,
        var.names.waf_acl,
        var.names.waf_metric,
        var.names.waf_rule_metric_prefix,
        var.names.waf_rate_limit_metric,
        var.names.waf_log_group,
      ] : n == null ? true : can(regex("^[A-Za-z0-9/_.:-]+$", n))
    ])
    error_message = "A name override must be non-empty and use only letters, digits and / _ . : -."
  }
}

variable "alias_target_override" {
  description = "Optional alias target for the web, API and extra-host DNS records. When set, those records point at this DNS name and hosted zone instead of this module's own load balancers, so a name can be served by another balancer without recreating anything here. Null (the default) keeps every record on this module's balancers."
  type = object({
    dns_name = string
    zone_id  = string
  })
  default = null
}
