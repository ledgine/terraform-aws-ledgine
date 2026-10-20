variable "name" {
  type        = string
  description = "Short name for this issuer, used for the bucket and key alias."
}

variable "subjects" {
  type        = list(string)
  description = <<-EOT
    The workload subjects this issuer is expected to mint assertions for. Recorded in
    the discovery document's metadata and used to scope the signing grant, so a
    workload cannot mint an assertion for a subject it was not provisioned for.
  EOT
  default     = []
}

variable "tags" {
  type    = map(string)
  default = {}
}
