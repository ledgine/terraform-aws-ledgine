# Cellarum AWS Terraform wiki

This repository contains reusable Terraform components for Cellarum on AWS. A deployment composes these components with its own provider configuration, state, inputs and reviewed release process.

## Component map

| Component | Source |
| --- | --- |
| Foundation | [modules/foundation](../modules/foundation) |
| PostgreSQL database | [modules/database](../modules/database) |
| ECS application services | [modules/service](../modules/service) |
| Host names, certificates and edge routing | [modules/edge](../modules/edge) |
| OIDC issuer and key publication | [modules/oidc-issuer](../modules/oidc-issuer) |

## Architecture and ownership

The components target the Cellarum container architecture: application services, database, file storage, edge access and supporting identity infrastructure. Read each component's variables, resources and outputs for its implemented surface.

Account, region, provider settings, resource names and tags are deployment inputs. State, real inventories, secret values and organization-specific delivery details stay with the consuming deployment. The reusable source does not establish which revision is running in any environment.

The [README](../README.md) explains extra host names and API revision retention. The [OIDC issuer guide](../modules/oidc-issuer/README.md) describes that component's interface. Existing deployments should adopt retention settings before a release replaces task definitions.

## Development and verification

Use Terraform formatting and validation for source changes, and the edge component's [Terraform tests](../modules/edge/tests) for host-name behavior. Verify consumer plans with their exact provider versions and reviewed inputs. An apply must use the saved plan that was reviewed.

Changes to Terraform components do not themselves deploy application containers. Deployment owners pin source revisions and immutable images through their own release paths.
