# Ledgine on AWS

[Repository wiki](wiki/README.md)

**Part of [Ledgine](https://github.com/ledgine): one ledger for what you hold, one engine for what you run.** Terraform to run Ledgine on AWS.

**Quick start.** Compose the modules with your own providers, state and inputs. The sections below describe each component.

**Related repositories.** [API](https://github.com/ledgine/ledgine-api) · [Web app](https://github.com/ledgine/ledgine-app-web) · [MCP server](https://github.com/ledgine/ledgine-mcp) · [CLI](https://github.com/ledgine/ledgine-cli) · [Mac app](https://github.com/ledgine/ledgine-app-swift) · [Windows app](https://github.com/ledgine/ledgine-app-csharp) · [Self-hosted Docker](https://github.com/ledgine/selfhosted-docker-ledgine) · [Azure Terraform](https://github.com/ledgine/terraform-azurerm-ledgine) · [Organization profile and architecture](https://github.com/ledgine/.github)

Terraform for running Ledgine on AWS: ECS Fargate for the API, workers and web app, RDS Postgres 16, S3 for files, Secrets Manager, and an ALB in front. Same container images as the Azure and Docker targets; only this module differs.

The repository contains foundation, database, service, edge and OIDC issuer components. Consumers compose them with their own providers, state and deployment inputs. Azure deployment source lives in `terraform-azurerm-ledgine`.

The module stays deployment-agnostic. The caller passes the account id, region and provider configuration, and every resource name and tag comes from inputs. That way one deployment can share an AWS account with other workloads and later move to its own account without changing the module.

## First-install names

Set these arguments in the caller's module blocks. The `app_tag` input supplies the `app`
tag and takes precedence over `tags.app`.

| Module | Arguments for a new Ledgine deployment |
| --- | --- |
| `foundation`, `database`, `edge`, `service` | `name = "ledgine"` and `app_tag = "ledgine"` |
| `database` | `database_name = "ledgine"` and `database_username = "ledgine"` |

Use a new state for a first install. For an existing deployment, keep its state key and current
names, database user and app tag when upgrading. Changing those inputs can replace resources or
change access policies that depend on the tag. The implicit database names and app tags still
resolve to `cellarum` for deployed consumers that relied on the original defaults.

`database_identifier` defaults to the database module's `name`. Set it explicitly when the RDS
instance identifier needs to differ from the deployment name. The initial database name and
master username are separate inputs. Review the saved plan and the endpoint change before
updating an existing instance identifier.

The service module configures the web container with `LEDGINE_*` names. By default it also supplies matching `CELLARUM_*` settings for older web images. Set `web_legacy_environment_names = false` when every web image you may deploy or roll back to reads `LEDGINE_*`. Pass API settings through `api_environment`.

## More host names for the web app

One deployment can answer on several names: the main `host_name`, plus names that open a narrower view of the same app, such as a storefront. The app chooses the view from the request's Host header, so the `edge` module routes every extra name to the same web service as `host_name`, behind the same firewall. The API keeps its own name. Each extra name gets its own certificate, attached to the HTTPS listener beside the main one, so adding or removing a name never replaces the main certificate.

List them in `extra_host_names`. A name with a `zone_id` lives in a Route 53 zone this deployment manages, and the module creates its validation record and alias record. A name without one lives in DNS someone else runs.

```hcl
module "edge" {
  source = "./modules/edge"

  name              = "ledgine"
  app_tag           = "ledgine"
  host_name         = "ledgine.example.org"
  api_host_name     = "api.ledgine.example.org"
  zone_id           = aws_route53_zone.ledgine.zone_id
  vpc_id            = var.vpc_id
  vpc_cidr          = var.vpc_cidr
  public_subnet_ids = var.public_subnet_ids

  extra_host_names = [
    { name = "shop.ledgine.example.org", zone_id = aws_route53_zone.ledgine.zone_id },
    { name = "shop.example.org" },
  ]
}
```

A name outside a managed zone needs these steps, because the module cannot write to that DNS and does not wait on it:

1. Apply. The module requests the certificate and does not attach it yet.
2. Read `external_dns_records` and ask whoever runs that DNS to create both records for the name: `validation` (a CNAME that proves control to ACM) and `host` (a CNAME pointing the name at the load balancer).
3. Once ACM shows the certificate as issued, set `validated = true` on that name and apply again. The certificate then attaches to the listener and the name serves over HTTPS.

Keep the validation CNAME in place afterwards, so ACM can renew the certificate.

Read the records to hand over with this command.

```sh
terraform output -json external_dns_records
```

The `edge` module's outputs `web_urls` (the main host followed by each extra name) and `external_dns_records` (keyed by name, each with `validation`, `host` and `validated`) cover both cases. With `extra_host_names` left empty, the module plans exactly as before.

To sign in on each extra name rather than on `host_name` alone, set `web_sign_in_follows_host = true` on the `service` module. The web task then gets `WEB_URL` instead of `AUTH_URL`, so the app serves its main address and every host with an active site, and sends people back to the host they signed in on. Register each name's `https://<name>/api/auth/callback/microsoft-entra-id` with the identity provider first. Left false, sign-in stays on `web_url`.

## Signing in without stored secrets

Two secrets of a deployment can be replaced by the tasks' own roles. Both are off until their input is set, and a plan without them does not change.

- **The web app's client secret**, which ends on a date. Compose an `oidc-issuer` for the web app alone, with the service's `web_task_role_arn` as its only entry in `signer_role_arns`: Entra trusts issuer and subject together, so any other workload that may sign with the key could sign in as the web app. Add a federated credential on the web app's registration with that `issuer_url` and a subject of your choice. Then replace `web_client_secret_arn` with `web_sign_in_assertion = { issuer, key_arn, subject }`. Remove the client secret after somebody has signed in.
- **The database password.** Set `iam_authentication = true` on `database`, make the owner role and the new user with the statements in `docs/CREDENTIALS.md` of ledgine-api, then set `database_iam` on `service`. The secret with the password stays, for a rollback and for database administration. When the database module's master user makes both roles, it keeps signing in with its password.

Each needs an image that reads the new settings: `AUTH_OIDC_ASSERTION` for the web app and `DATABASE_AUTH` for the API.

## API revision retention

The service module retains prior API task revisions for rollback. On an existing deployment, adopt the retention setting without changing the image before releasing a new revision. Replacing a revision then leaves the previous revision registered and avoids requiring global task-deregistration authority.
