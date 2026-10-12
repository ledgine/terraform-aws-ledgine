# Cellarum on AWS

Terraform for running Cellarum on AWS, mirroring `terraform-aws-reportmate`: ECS Fargate for the API, workers and web app, RDS Postgres 16, S3 for files, Secrets Manager, and an ALB in front. Same container images as the Azure and Docker targets; only this module differs.

Scaffold only. The Azure module (`terraform-azurerm-cellarum`) is built first, as it is the production target.
