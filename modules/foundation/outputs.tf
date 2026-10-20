output "vpc_id" { value = aws_vpc.main.id }
output "public_subnet_ids" { value = aws_subnet.public[*].id }
output "private_subnet_ids" { value = aws_subnet.private[*].id }
output "kms_key_arn" { value = aws_kms_key.main.arn }
output "repository_urls" { value = { for k, r in aws_ecr_repository.image : k => r.repository_url } }
output "zone_id" { value = try(aws_route53_zone.main[0].zone_id, null) }
output "zone_name_servers" { value = try(aws_route53_zone.main[0].name_servers, []) }
