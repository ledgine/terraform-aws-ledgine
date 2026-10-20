# oidc-issuer

An OIDC issuer inside the AWS account, so Cellarum's jobs can sign in to Entra by workload
identity federation instead of holding a secret. The signing key is a KMS asymmetric key that
never leaves KMS: a job builds a JWT (`iss` = `issuer_url`, `aud` = `api://AzureADTokenExchange`,
`sub` = its subject), signs it with `kms:Sign`, and exchanges it at Entra's token endpoint as a
`client_assertion`. The discovery document and JWKS are served through CloudFront from a private
bucket. Add a federated identity credential on the Entra app with this `issuer_url` and subject.
