variable "regions" {
  description = <<-EOT
    The account's source Regions, keyed by Region code. For each: the foundation's keys in that Region, the names of the
    invocation log group and of the bucket for large invocation bodies, the application inference profiles to create
    (keyed by profile name, each copying either a system-defined inference profile or a foundation model), and the quota
    increases to request, keyed by a label, each from the expected peak.
  EOT
  type = map(object({
    data_key_arn               = string
    logs_key_arn               = string
    invocation_log_group_name  = string
    invocation_log_bucket_name = string
    profiles = map(object({
      system_profile_id = optional(string)
      model_id          = optional(string)
    }))
    quota_requests = optional(map(object({
      service_code  = string
      quota_code    = string
      expected_peak = number
    })), {})
  }))

  validation {
    condition     = length(var.regions) > 0 && alltrue([for region in keys(var.regions) : can(regex("^[a-z]{2,4}(-[a-z]+)+-[0-9]+$", region))])
    error_message = "regions must name at least one Region, each by its code, such as us-east-1."
  }

  validation {
    condition = alltrue(flatten([
      for region, settings in var.regions : [
        for arn in [settings.data_key_arn, settings.logs_key_arn] :
        can(regex("^arn:aws[a-z-]*:kms:${region}:[0-9]{12}:key/[a-f0-9-]{36}$", arn))
      ]
    ]))
    error_message = "Each Region's data_key_arn and logs_key_arn must be key ARNs (not aliases) in that Region."
  }

  validation {
    condition = alltrue([
      for settings in values(var.regions) :
      can(regex("^[.\\-_/#A-Za-z0-9]{1,512}$", settings.invocation_log_group_name)) && !startswith(settings.invocation_log_group_name, "aws/")
    ])
    error_message = "Each invocation_log_group_name must be 1 to 512 letters, digits or . - _ / #, and must not start with aws/."
  }

  validation {
    condition = alltrue([
      for settings in values(var.regions) :
      can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", settings.invocation_log_bucket_name)) && !strcontains(settings.invocation_log_bucket_name, "--")
    ])
    error_message = "Each invocation_log_bucket_name must be a bucket name of 3 to 63 lowercase letters, digits or single hyphens."
  }

  validation {
    condition = alltrue(flatten([
      for settings in values(var.regions) : [
        for name, profile in settings.profiles :
        length(name) <= 64 && can(regex("^([0-9a-zA-Z][ _-]?)+$", name)) && (profile.system_profile_id == null) != (profile.model_id == null)
      ]
    ]))
    error_message = "Each profile needs a name of at most 64 letters, digits, spaces, underscores or hyphens, and exactly one of system_profile_id and model_id."
  }

  validation {
    condition = alltrue(flatten([
      for settings in values(var.regions) : [
        for request in values(settings.quota_requests) :
        can(regex("^[a-z0-9-]+$", request.service_code)) && can(regex("^L-[A-F0-9]{8}$", request.quota_code)) && request.expected_peak > 0
      ]
    ]))
    error_message = "Each quota request needs a service code such as bedrock, a quota code such as L-12345678, and an expected peak above zero."
  }
}

variable "invocation_log_retention_in_days" {
  description = "Days the invocation log group and the bucket keep invocation logs: 90 unless the installation's contract sets another period."
  type        = number
  default     = 90
  nullable    = false

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.invocation_log_retention_in_days)
    error_message = "invocation_log_retention_in_days must be a period CloudWatch Logs offers, such as 90."
  }
}

variable "invocation_logging_role_name" {
  description = "Name of the role Amazon Bedrock assumes to write invocation logs to the log groups."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9+=,.@_-]{1,64}$", var.invocation_logging_role_name))
    error_message = "invocation_logging_role_name must be 1 to 64 letters, digits or + = , . @ _ -."
  }
}

variable "role_path" {
  description = "IAM path for the roles and the Deny policy this module creates. An account may put its AI roles and policies under their own path."
  type        = string
  default     = "/"
  nullable    = false

  validation {
    condition     = length(var.role_path) <= 512 && can(regex("^/([A-Za-z0-9+=,.@_-]+/)*$", var.role_path))
    error_message = "role_path must start and end with a slash, such as / or /ai/, and hold at most 512 characters."
  }
}

variable "permissions_boundary_arn" {
  description = "Permissions boundary for the roles this module creates, or null for none. The account's apply role may require one on every role it writes."
  type        = string
  nullable    = true

  validation {
    condition     = var.permissions_boundary_arn == null || can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:policy/.+$", var.permissions_boundary_arn))
    error_message = "permissions_boundary_arn must be an IAM policy ARN or null."
  }
}

variable "budget" {
  description = <<-EOT
    The account's monthly cost budget in USD. Notifications at 80% and 100% of actual and forecast spend go to the alert
    topic and the contacts (the client's owner). With spend_limit hard, an AWS Budgets action at 100% of actual spend
    attaches a Deny on model and search calls to stop_role_arns (the gateway, search and MCP gateway roles, never the
    canary), through the role stop_role_name and the policy stop_policy_name.
  EOT
  type = object({
    name             = string
    monthly_limit    = number
    spend_limit      = string
    alert_topic_arn  = string
    contacts         = list(string)
    stop_role_arns   = optional(list(string), [])
    stop_role_name   = optional(string)
    stop_policy_name = optional(string)
  })

  validation {
    condition     = can(regex("^[^:\\\\]{1,100}$", var.budget.name))
    error_message = "budget.name must be 1 to 100 characters without : or \\."
  }

  validation {
    condition     = var.budget.monthly_limit > 0
    error_message = "budget.monthly_limit must be above zero."
  }

  validation {
    condition     = contains(["soft", "hard"], var.budget.spend_limit)
    error_message = "budget.spend_limit must be soft or hard."
  }

  validation {
    condition     = can(regex("^arn:aws[a-z-]*:sns:[a-z0-9-]+:[0-9]{12}:[A-Za-z0-9_-]{1,256}$", var.budget.alert_topic_arn))
    error_message = "budget.alert_topic_arn must be an SNS topic ARN."
  }

  validation {
    condition     = length(var.budget.contacts) <= 10 && length(distinct(var.budget.contacts)) == length(var.budget.contacts) && alltrue([for contact in var.budget.contacts : can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", contact))])
    error_message = "budget.contacts must be at most 10 distinct email addresses."
  }

  validation {
    condition = var.budget.spend_limit == "soft" ? (
      length(var.budget.stop_role_arns) == 0 && var.budget.stop_role_name == null && var.budget.stop_policy_name == null
      ) : (
      length(var.budget.stop_role_arns) > 0 && var.budget.stop_role_name != null && var.budget.stop_policy_name != null
    )
    error_message = "A hard spend limit needs stop_role_arns, stop_role_name and stop_policy_name; a soft one takes none of them."
  }

  validation {
    condition = alltrue([
      for arn in var.budget.stop_role_arns :
      can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:role/([A-Za-z0-9+=,.@_-]+/)*[A-Za-z0-9+=,.@_-]{1,64}$", arn))
    ]) && length(distinct(var.budget.stop_role_arns)) == length(var.budget.stop_role_arns)
    error_message = "budget.stop_role_arns must be distinct IAM role ARNs."
  }

  validation {
    condition     = var.budget.stop_role_name == null || can(regex("^[A-Za-z0-9+=,.@_-]{1,64}$", var.budget.stop_role_name))
    error_message = "budget.stop_role_name must be 1 to 64 letters, digits or + = , . @ _ -."
  }

  validation {
    condition     = var.budget.stop_policy_name == null || can(regex("^[A-Za-z0-9+=,.@_-]{1,128}$", var.budget.stop_policy_name))
    error_message = "budget.stop_policy_name must be 1 to 128 letters, digits or + = , . @ _ -."
  }
}
