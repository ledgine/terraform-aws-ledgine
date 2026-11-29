variable "name" {
  description = "The deployment's name, as given to the service module. Every resource name starts with it."
  type        = string
}
variable "api_image" {
  description = "The API image, pinned by digest. The scheduled commands are part of it, so use the image the API runs."
  type        = string
  validation {
    condition     = can(regex("@sha256:[0-9a-f]{64}$", var.api_image))
    error_message = "Pin api_image by its sha256 digest."
  }
}
variable "cluster_arn" { type = string }
variable "subnet_ids" { type = list(string) }
variable "security_group_id" {
  description = "The service module's tasks_security_group_id, which the database already admits."
  type        = string
}
variable "database_url_secret_arn" { type = string }
variable "kms_key_arn" {
  description = "The key that encrypts the database URL secret."
  type        = string
}
variable "domain_id" {
  description = "Id of the one domain whose sign-offs are sent."
  type        = string
  validation {
    condition     = can(regex("^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$", var.domain_id))
    error_message = "domain_id must be a lowercase UUID."
  }
}

variable "schedule_enabled" {
  description = "Run the pass on its schedule. Whether either flow sends is still each flow's own mode in the app."
  type        = bool
  default     = false
}
variable "handover_verified" {
  description = "Any earlier system that sent these sign-offs is stopped and drained, and its history is imported and checked. With no earlier system, set it once that is confirmed."
  type        = bool
  default     = false
}
variable "interval_minutes" {
  type    = number
  default = 5
  validation {
    condition     = var.interval_minutes >= 2 && var.interval_minutes <= 60 && floor(var.interval_minutes) == var.interval_minutes
    error_message = "interval_minutes must be a whole number from 2 to 60."
  }
}

variable "mail_enabled" {
  description = "Let the pass hand mail to Microsoft Graph. This is the pass's own switch: the API's MAIL_TRANSPORT is not changed."
  type        = bool
  default     = false
}
variable "mail" {
  description = "How the pass sends as one mailbox through Microsoft Graph, signing in by federation with no secret. Limit the application to that mailbox in Exchange."
  type = object({
    from             = string
    tenant_id        = string
    client_id        = string
    issuer_url       = string
    signing_key_arn  = string
    subject          = optional(string, "cellarum-mail")
    wordmark         = optional(string, "")
    wordmark_tagline = optional(string, "")
    footer           = optional(string, "")
  })
  default = null
  validation {
    condition = var.mail == null ? true : (
      can(regex("^[^@[:space:]]+@[^@[:space:]]+$", var.mail.from))
      && alltrue([for v in [var.mail.tenant_id, var.mail.client_id, var.mail.subject] : trimspace(v) != ""])
      && startswith(var.mail.issuer_url, "https://")
      && can(regex("^arn:aws[a-z-]*:kms:[a-z0-9-]+:[0-9]{12}:key/[0-9a-f-]+$", var.mail.signing_key_arn))
    )
    error_message = "mail needs a from address, tenant_id, client_id, subject, an https issuer_url and one full KMS key ARN."
  }
}

variable "teams_enabled" {
  description = "Let the pass write cards for held purchases, and run the worker that posts them. The API's Teams settings are not changed."
  type        = bool
  default     = false
}
variable "teams" {
  description = "The post-card service and the one procurement channel. Its worker signs in with its own key, never the mail one."
  type = object({
    channel         = string
    post_card_url   = string
    audience        = string
    tenant_id       = string
    client_id       = string
    issuer_url      = string
    signing_key_arn = string
    subject         = optional(string, "cellarum-teams")
  })
  default = null
  validation {
    condition = var.teams == null ? true : (
      alltrue([for v in [var.teams.channel, var.teams.audience, var.teams.tenant_id, var.teams.client_id, var.teams.subject] : trimspace(v) != ""])
      && startswith(var.teams.post_card_url, "https://")
      && startswith(var.teams.issuer_url, "https://")
      && can(regex("^arn:aws[a-z-]*:kms:[a-z0-9-]+:[0-9]{12}:key/[0-9a-f-]+$", var.teams.signing_key_arn))
    )
    error_message = "teams needs a channel, audience, tenant_id, client_id, subject, https post_card_url and issuer_url, and one full KMS key ARN."
  }
}

variable "web_url" {
  description = "The web app's address, for links in emails and cards."
  type        = string
}
variable "environment" {
  description = "Other API settings the commands need, such as OWN_PAYEES and LESSOR_PAYEES. Give the API the same values. Delivery settings and secrets are refused here."
  type        = map(string)
  default     = {}
  validation {
    condition = alltrue([
      for k in keys(var.environment) :
      !can(regex("^(MAIL|SMTP|GRAPH|TEAMS)_", upper(k)))
      && !contains(["DATABASE_URL", "WEB_URL", "AWS_REGION", "SENSITIVE_KEYS", "BOOTSTRAP_API_KEY", "DELIVERY_SIGNING_SECRET"], upper(k))
    ])
    error_message = "Set delivery with mail, teams and web_url. Secrets never go in environment."
  }
}

variable "alert_subscriptions" {
  description = "Who hears about a failed run, as SNS protocol and endpoint. Email subscriptions must be confirmed before they deliver. The schedule cannot be enabled without one."
  type = map(object({
    protocol = string
    endpoint = string
  }))
  default = {}
}

variable "cpu_architecture" {
  type    = string
  default = "ARM64"
}
variable "cpu" {
  type    = number
  default = 512
}
variable "memory" {
  type    = number
  default = 1024
}
variable "log_retention_days" {
  type    = number
  default = 90
}
variable "tags" {
  type    = map(string)
  default = {}
}
