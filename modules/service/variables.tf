variable "name" { type = string }
variable "app_tag" {
  type    = string
  default = "cellarum"
}
variable "vpc_id" { type = string }
variable "subnet_ids" {
  description = "Subnets for the tasks. They take public addresses for outbound calls; inbound is limited by security group."
  type        = list(string)
}
variable "alb_security_group_id" { type = string }
variable "web_target_group_arn" { type = string }
variable "database_security_group_id" { type = string }
variable "database_url_secret_arn" { type = string }
variable "kms_key_arn" { type = string }
variable "api_image" { type = string }
variable "web_image" { type = string }
variable "web_url" { type = string }
variable "tenant_id" { type = string }
variable "api_client_id" { type = string }
variable "web_client_id" { type = string }
variable "web_client_secret_arn" {
  description = "Secrets Manager secret holding the web app's Entra client secret. Leave it null with web_sign_in_assertion."
  type        = string
  default     = null
  validation {
    condition     = (var.web_client_secret_arn == null) != (var.web_sign_in_assertion == null)
    error_message = "Set exactly one of web_client_secret_arn and web_sign_in_assertion."
  }
}
variable "web_sign_in_assertion" {
  description = "Sign the web app in to Entra with a short statement signed in KMS instead of a client secret: the oidc-issuer module's issuer_url and kms_key_arn, and the subject named in the federated credential on the web app's registration. List web_task_role_arn in that module's signer_role_arns. Needs a web image that reads AUTH_OIDC_ASSERTION."
  type = object({
    issuer  = string
    key_arn = string
    subject = string
  })
  default = null
}
variable "database_iam" {
  description = "Sign the API in to the database with its task role instead of the password in database_url_secret_arn: the database module's address and resource_id, the database user that holds rds_iam, and the role that owns the tables (docs/CREDENTIALS.md in ledgine-api has the statements that make both). Needs iam_authentication on the database and an API image that reads DATABASE_AUTH. The secret stays readable, so an earlier revision can still start."
  type = object({
    address     = string
    resource_id = string
    user        = string
    owner_role  = string
    database    = string
    port        = optional(number, 5432)
  })
  default = null
}
variable "admin_role" {
  description = "App role on the API that grants platform administration."
  type        = string
}
variable "extra_client_ids" {
  description = "Further Entra clients allowed to call the API, such as an import CLI."
  type        = list(string)
  default     = []
}
variable "api_environment" {
  description = "Extra API settings, such as DISABLED_MODULES."
  type        = map(string)
  default     = {}
}
variable "api_secrets" {
  description = "Extra API settings read from Secrets Manager at task start, as environment variable name to secret ARN, such as SENSITIVE_KEYS. The task execution role may read each one."
  type        = map(string)
  default     = {}
  validation {
    condition     = !contains(keys(var.api_secrets), "DATABASE_URL")
    error_message = "DATABASE_URL comes from database_url_secret_arn."
  }
  validation {
    condition = alltrue([
      for arn in values(var.api_secrets) :
      can(regex("^arn:aws[a-z-]*:secretsmanager:[a-z0-9-]+:[0-9]{12}:secret:[^*?]+$", arn))
    ])
    error_message = "Each api_secrets value must be one full Secrets Manager secret ARN, with no wildcards."
  }
}
variable "web_environment" {
  description = "Extra web app settings, such as LEDGINE_ENVIRONMENT. Left empty, the web task is unchanged."
  type        = map(string)
  default     = {}
}
variable "web_secrets" {
  description = "Extra web app settings read from Secrets Manager at task start, as environment variable name to secret ARN, such as LEDGINE_DEMO_API_KEY. The shared task execution role may read each one."
  type        = map(string)
  default     = {}
  validation {
    condition = alltrue([
      for arn in values(var.web_secrets) :
      can(regex("^arn:aws[a-z-]*:secretsmanager:[a-z0-9-]+:[0-9]{12}:secret:[^*?]+$", arn))
    ])
    error_message = "Each web_secrets value must be one full Secrets Manager secret ARN, with no wildcards."
  }
}
variable "web_sign_in_follows_host" {
  description = "Sign in on whichever host a request came to, for a web app that answers on several names (the edge module's extra_host_names, each opened as a site). The web task then gets WEB_URL = web_url and no AUTH_URL, so the app serves web_url and the hosts with an active site, and each host's callback must be registered with Entra. Left false, AUTH_URL = web_url and sign-in stays on that one address."
  type        = bool
  default     = false
}
variable "web_session_secret_rotation" {
  description = "A label for the web session secret. Changing it generates a new secret and redeploys the web service, which signs everyone out. Left null, the secret is never rotated."
  type        = string
  default     = null
}
variable "shared_execution_reads_database_url" {
  description = "Keep the database URL readable by the shared execution role, for API task revisions registered before the API had its own execution role. Set false once no revision a deployment could roll back to uses the shared role."
  type        = bool
  default     = true
}
variable "web_legacy_environment_names" {
  description = "Also write the former CELLARUM_* settings for web images that predate LEDGINE_* support. Set false once the web images you may deploy or roll back to read LEDGINE_*."
  type        = bool
  default     = true
}
variable "environment_label" {
  description = "The environment label (LEDGINE_ENVIRONMENT) shown in the web app. Empty shows no label."
  type        = string
  default     = ""
}
variable "time_zone" {
  type    = string
  default = "UTC"
}
variable "cpu_architecture" {
  type    = string
  default = "ARM64"
}
variable "api_cpu" {
  type    = number
  default = 512
}
variable "api_memory" {
  type    = number
  default = 1024
}
variable "web_cpu" {
  type    = number
  default = 512
}
variable "web_memory" {
  type    = number
  default = 1024
}
variable "api_count" {
  type    = number
  default = 1
}
variable "web_count" {
  type    = number
  default = 1
}
variable "log_retention_days" {
  type    = number
  default = 90
}
variable "tags" {
  type    = map(string)
  default = {}
}
variable "api_url" {
  description = "HTTPS address of the API's internal load balancer."
  type        = string
}
variable "api_target_group_arn" { type = string }
variable "api_alb_security_group_id" { type = string }
variable "api_public_target_group_arn" {
  description = "Target group on the public load balancer for the API, when it is published."
  type        = string
  default     = null
}

variable "names" {
  description = <<-EOT
    Per-resource names for the service module: cluster, log_group_prefix (the log groups are <prefix>/api and <prefix>/web), tasks_security_group, session_secret, execution_role, api_execution_role, task_role, api_task_role, api_family and web_family.
    Every field is optional. A field left unset keeps the name derived from the name
    input, so an existing caller plans no change. Most of these names cannot change in
    place: setting one on a live resource replaces it.
  EOT
  type = object({
    cluster              = optional(string)
    log_group_prefix     = optional(string)
    tasks_security_group = optional(string)
    session_secret       = optional(string)
    execution_role       = optional(string)
    api_execution_role   = optional(string)
    task_role            = optional(string)
    api_task_role        = optional(string)
    api_family           = optional(string)
    web_family           = optional(string)
  })
  default = {}

  validation {
    condition = alltrue([
      for n in [
        var.names.cluster,
        var.names.log_group_prefix,
        var.names.tasks_security_group,
        var.names.session_secret,
        var.names.execution_role,
        var.names.api_execution_role,
        var.names.task_role,
        var.names.api_task_role,
        var.names.api_family,
        var.names.web_family,
      ] : n == null ? true : can(regex("^[A-Za-z0-9/_.:-]+$", n))
    ])
    error_message = "A name override must be non-empty and use only letters, digits and / _ . : -."
  }
}
