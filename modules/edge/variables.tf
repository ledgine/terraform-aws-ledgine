variable "name" { type = string }
variable "app_tag" {
  type    = string
  default = "cellarum"
}
variable "host_name" {
  description = "The web app's name, such as cellarum.example.org."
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
  description = "The API's name, resolving to the internal load balancer, such as api.cellarum.example.org."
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
