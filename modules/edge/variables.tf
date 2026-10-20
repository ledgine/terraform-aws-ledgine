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
