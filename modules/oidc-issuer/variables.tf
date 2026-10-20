variable "name" {
  type        = string
  description = "Short name for this issuer, used for the bucket and key alias."
}

variable "subjects" {
  type        = list(string)
  description = <<-EOT
    The workload subjects this issuer is expected to mint assertions for. Recorded in
    the discovery document's metadata only. KMS cannot check what a signer puts in the
    token, so any role in signer_role_arns can sign for any subject: give each subject
    its own issuer when that matters.
  EOT
  default     = []
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "writer_principal_arns" {
  description = "IAM principal ARNs (wildcards allowed) besides the publisher that may write the issuer documents: the roles that apply this module."
  type        = list(string)
}

variable "signer_role_arns" {
  description = "The only roles allowed to sign assertions with this issuer's key."
  type        = list(string)
}
