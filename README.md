# Cellarum on AWS

Terraform for running Cellarum on AWS, mirroring `terraform-aws-reportmate`: ECS Fargate for the API, workers and web app, RDS Postgres 16, S3 for files, Secrets Manager, and an ALB in front. Same container images as the Azure and Docker targets; only this module differs.

Scaffold only. This is the first production target, and it is built next. The Azure module (`terraform-azurerm-cellarum`) stays a supported install target.

The module stays deployment-agnostic. The caller passes the account id, region and provider configuration, and every resource name and tag comes from inputs. That way one deployment can share an AWS account with other workloads and later move to its own account without changing the module.
