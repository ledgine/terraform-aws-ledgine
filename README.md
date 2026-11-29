# Cellarum on AWS

[Repository wiki](wiki/README.md)

Terraform for running Cellarum on AWS, mirroring `terraform-aws-reportmate`: ECS Fargate for the API, workers and web app, RDS Postgres 16, S3 for files, Secrets Manager, and an ALB in front. Same container images as the Azure and Docker targets; only this module differs.

The repository contains foundation, database, service, edge, okay-to-pay and OIDC issuer components. Consumers compose them with their own providers, state and deployment inputs. Azure deployment source lives in `terraform-azurerm-cellarum`.

The module stays deployment-agnostic. The caller passes the account id, region and provider configuration, and every resource name and tag comes from inputs. That way one deployment can share an AWS account with other workloads and later move to its own account without changing the module.

## More host names for the web app

One deployment can answer on several names: the main `host_name`, plus names that open a narrower view of the same app, such as a storefront. The app chooses the view from the request's Host header, so the `edge` module routes every extra name to the same web service as `host_name`, behind the same firewall. The API keeps its own name. Each extra name gets its own certificate, attached to the HTTPS listener beside the main one, so adding or removing a name never replaces the main certificate.

List them in `extra_host_names`. A name with a `zone_id` lives in a Route 53 zone this deployment manages, and the module creates its validation record and alias record. A name without one lives in DNS someone else runs.

```hcl
module "edge" {
  source = "./modules/edge"

  host_name     = "cellarum.example.org"
  api_host_name = "api.cellarum.example.org"
  zone_id       = aws_route53_zone.cellarum.zone_id

  extra_host_names = [
    { name = "shop.cellarum.example.org", zone_id = aws_route53_zone.cellarum.zone_id },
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

## Scheduled okay-to-pay pass

The `okay-to-pay` module runs the API image's own okay-to-pay command for one domain, in its own task. Its mail and Teams settings belong to that task alone, so turning them on starts no other email or card; the API's delivery settings do not change. Everything is off by default, with separate switches:

- `mail_enabled` lets the pass send through Microsoft Graph as the one mailbox in `mail.from`.
- `teams_enabled` lets the pass write cards for held purchases, and adds a second task that posts them. Cards for holds made through the API need Teams on the API too.
- `schedule_enabled` starts the clock. It needs `mail_enabled`, `handover_verified` and at least one entry in `alert_subscriptions`.
- Each flow's mode stays in the app.

Create the module with delivery off first, because an issuer's key policy can only name roles that already exist. Then create one `oidc-issuer` for mail and another for Teams, with the matching role from `task_role_arns` as each one's only signer.

Limit the mail application to its one mailbox with Exchange role-based access control for applications. Do not also grant it Microsoft Graph's `Mail.Send` in Entra: that grant covers every mailbox, and the two add together. To avoid needing Send As, set `mail.from` to the same address the sign-offs are sent from.

Every failed run is sent to the alert topic, including a task that cannot start. Once the schedule is on, so is no finished pass for three intervals. Runs may overlap; the app's delivery claims stop the same sign-off being sent twice. While a flow's mode is on and the API's mail is off, do not dispatch sign-offs through the API: it would try to send them and record the failures.

Give the API the same `OWN_PAYEES` and `LESSOR_PAYEES` values through the `service` module's `api_environment`.

## API revision retention

The service module retains prior API task revisions for rollback. On an existing deployment, adopt the retention setting without changing the image before releasing a new revision. Replacing a revision then leaves the previous revision registered and avoids requiring global task-deregistration authority.
