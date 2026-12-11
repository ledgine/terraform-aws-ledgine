# An OIDC issuer for AWS workloads that need to authenticate to Entra without a secret.
# See README.md for why Cognito is not a substitute and how the exchange works.

data "aws_caller_identity" "current" {}

locals {
  n = {
    bucket                = coalesce(var.names.bucket, "${var.name}-oidc-issuer-${data.aws_caller_identity.current.account_id}")
    kms_alias             = coalesce(var.names.kms_alias, "alias/${var.name}-oidc-signing")
    origin_access_control = coalesce(var.names.origin_access_control, "${var.name}-oidc-issuer")
    publisher             = coalesce(var.names.publisher, "${var.name}-oidc-publisher")
  }

  # Entra fetches "<issuer>/.well-known/openid-configuration", so the issuer must be the
  # exact HTTPS origin serving those objects.
  #
  # Served through CloudFront rather than the S3 REST endpoint. The direct endpoint needs a
  # public bucket policy, and this account enforces S3 Block Public Access at the account
  # level -- PutBucketPolicy is refused outright, and that setting is worth keeping. With
  # Origin Access Control the bucket stays fully private and the policy grants CloudFront,
  # not the world.
  issuer_url = "https://${aws_cloudfront_distribution.issuer.domain_name}"
}

# ── Signing key ───────────────────────────────────────────────────────────────
# RSA rather than ECC because Entra's assertion validation accepts RS256 broadly, and
# the private key never leaves KMS -- the workload calls kms:Sign.
resource "aws_kms_key" "signing" {
  description              = "OIDC assertion signing key for ${var.name} (Entra federation)"
  key_usage                = "SIGN_VERIFY"
  customer_master_key_spec = "RSA_2048"
  enable_key_rotation      = false # KMS cannot rotate asymmetric keys; rotation is a new key + JWKS publish
  policy                   = data.aws_iam_policy_document.signing.json
  tags                     = var.tags
}

# The account administers the key but cannot sign with it through IAM: signing is granted here
# to the named workload roles only, so no IAM policy elsewhere can widen who mints assertions.
data "aws_iam_policy_document" "signing" {
  statement {
    sid         = "AccountAdministersButDoesNotSign"
    not_actions = ["kms:Sign"]
    resources   = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }
  statement {
    sid       = "NamedWorkloadsSign"
    actions   = ["kms:Sign"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = var.signer_role_arns
    }
  }
  statement {
    sid       = "PublisherReadsPublicKey"
    actions   = ["kms:GetPublicKey", "kms:DescribeKey"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${local.n.publisher}"]
    }
  }
}

resource "aws_kms_alias" "signing" {
  name          = local.n.kms_alias
  target_key_id = aws_kms_key.signing.key_id
}

# ── Published documents ───────────────────────────────────────────────────────
resource "aws_s3_bucket" "issuer" {
  bucket = local.n.bucket
  tags   = var.tags
}

# The bucket stays private. Entra reaches the documents through CloudFront.
resource "aws_s3_bucket_public_access_block" "issuer" {
  bucket                  = aws_s3_bucket.issuer.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_cloudfront_origin_access_control" "issuer" {
  name                              = local.n.origin_access_control
  description                       = "Reads the OIDC discovery document and JWKS for ${var.name}."
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "issuer" {
  enabled     = true
  comment     = "Entra OIDC issuer for ${var.name}"
  price_class = "PriceClass_100"

  origin {
    domain_name              = aws_s3_bucket.issuer.bucket_regional_domain_name
    origin_id                = "issuer"
    origin_access_control_id = aws_cloudfront_origin_access_control.issuer.id
  }

  default_cache_behavior {
    target_origin_id       = "issuer"
    viewer_protocol_policy = "https-only"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true

    # CachingOptimized. The documents change only on a key rotation, and Entra
    # tolerates a cached JWKS -- it retries on a verification failure.
    cache_policy_id = "658327ea-f89d-4fab-a63d-7e88639e58f6"
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }

  tags = var.tags
}

# Grants CloudFront, not the world, so nothing here is a public policy and account-level
# Block Public Access stays fully on.
resource "aws_s3_bucket_policy" "issuer" {
  bucket = aws_s3_bucket.issuer.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowCloudFrontRead"
      Effect    = "Allow"
      Principal = { Service = "cloudfront.amazonaws.com" }
      Action    = "s3:GetObject"
      Resource = [
        "${aws_s3_bucket.issuer.arn}/.well-known/openid-configuration",
        "${aws_s3_bucket.issuer.arn}/keys",
      ]
      Condition = {
        StringEquals = {
          "AWS:SourceArn" = aws_cloudfront_distribution.issuer.arn
        }
      }
      },
      {
        # Whoever can rewrite these two documents can mint tokens Entra trusts, so only the
        # JWKS publisher and the named deployers may change them.
        Sid       = "OnlyPublisherAndDeployersWrite"
        Effect    = "Deny"
        Principal = "*"
        Action    = ["s3:PutObject", "s3:DeleteObject", "s3:DeleteObjectVersion", "s3:PutObjectAcl"]
        Resource = [
          "${aws_s3_bucket.issuer.arn}/.well-known/openid-configuration",
          "${aws_s3_bucket.issuer.arn}/keys",
        ]
        Condition = {
          ArnNotLike = {
            "aws:PrincipalArn" = concat([aws_iam_role.publisher.arn], var.writer_principal_arns)
          }
        }
    }]
  })
}

resource "aws_s3_bucket_versioning" "issuer" {
  bucket = aws_s3_bucket.issuer.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_object" "discovery" {
  bucket       = aws_s3_bucket.issuer.id
  key          = ".well-known/openid-configuration"
  content_type = "application/json"

  # Only the fields Entra reads. jwks_uri has no ".json" suffix so the object key and the
  # URL agree; S3 serves it by exact key.
  content = jsonencode({
    issuer                                = local.issuer_url
    jwks_uri                              = "${local.issuer_url}/keys"
    response_types_supported              = ["id_token"]
    subject_types_supported               = ["public"]
    id_token_signing_alg_values_supported = ["RS256"]
    # Not read by Entra; recorded so the provisioned subjects are visible at the issuer.
    x_provisioned_subjects = var.subjects
  })
}

# ── JWKS ──────────────────────────────────────────────────────────────────────
# The public key has to be published as a JWK, which means the RSA modulus and exponent
# base64url-encoded. Terraform cannot parse a DER public key, so a small function does it
# once at apply time and writes the result to S3.
data "archive_file" "publisher" {
  type             = "zip"
  source_file      = "${path.module}/publisher/publish_jwks.py"
  output_path      = "${path.module}/.publisher.zip"
  output_file_mode = "0644"
}

resource "aws_iam_role" "publisher" {
  name = local.n.publisher

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = var.tags
}

resource "aws_iam_role_policy" "publisher" {
  role = aws_iam_role.publisher.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["kms:GetPublicKey"]
        Resource = aws_kms_key.signing.arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = "${aws_s3_bucket.issuer.arn}/keys"
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:*:*:*"
      },
    ]
  })
}

resource "aws_lambda_function" "publisher" {
  function_name    = local.n.publisher
  role             = aws_iam_role.publisher.arn
  handler          = "publish_jwks.handler"
  runtime          = "python3.12"
  timeout          = 30
  filename         = data.archive_file.publisher.output_path
  source_code_hash = data.archive_file.publisher.output_base64sha256

  environment {
    variables = {
      KMS_KEY_ID = aws_kms_key.signing.key_id
      BUCKET     = aws_s3_bucket.issuer.id
    }
  }

  tags = var.tags
}

# Runs on every apply. Publishing the JWKS is idempotent, and re-running it is how a key
# rotation reaches the issuer.
resource "aws_lambda_invocation" "publish_jwks" {
  function_name = aws_lambda_function.publisher.function_name
  input         = jsonencode({})

  triggers = {
    key = aws_kms_key.signing.key_id
  }

  depends_on = [aws_iam_role_policy.publisher, aws_s3_bucket_policy.issuer]
}
