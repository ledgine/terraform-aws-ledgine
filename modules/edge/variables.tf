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
