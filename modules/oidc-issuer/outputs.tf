output "issuer_url" {
  value       = local.issuer_url
  description = "Use as the issuer on the Entra federated identity credential."
}

output "kms_key_arn" {
  value       = aws_kms_key.signing.arn
  description = "Grant kms:Sign on this to any workload that mints an assertion."
}

output "kms_key_id" {
  value = aws_kms_key.signing.key_id
}
