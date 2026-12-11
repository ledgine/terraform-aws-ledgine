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

variable "names" {
  description = <<-EOT
    Per-resource names for the issuer module: bucket, kms_alias (including the alias/ prefix), origin_access_control and publisher (the publisher role and Lambda function share it).
    Every field is optional. A field left unset keeps the name derived from the name
    input, so an existing caller plans no change. Most of these names cannot change in
    place: setting one on a live resource replaces it.
  EOT
  type = object({
    bucket                = optional(string)
    kms_alias             = optional(string)
    origin_access_control = optional(string)
    publisher             = optional(string)
  })
  default = {}

  validation {
    condition = alltrue([
      for n in [
        var.names.bucket,
        var.names.kms_alias,
        var.names.origin_access_control,
        var.names.publisher,
      ] : n == null ? true : can(regex("^[A-Za-z0-9/_.:-]+$", n))
    ])
    error_message = "A name override must be non-empty and use only letters, digits and / _ . : -."
  }
}
