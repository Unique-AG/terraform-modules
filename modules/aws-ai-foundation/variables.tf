variable "region" {
  description = "Region for the keys and the topic, or null for the provider's Region. An account that serves several Regions calls the module once for each."
  type        = string
  default     = null

  validation {
    condition     = var.region == null || can(regex("^[a-z]{2,4}(-[a-z]+)+-[0-9]+$", var.region))
    error_message = "region must be an AWS Region code, such as us-east-1, or null."
  }
}

variable "names" {
  description = "Names from the naming module: the alias of each key without the alias/ prefix, the alert topic's name, the invocation log group's name, and the name of the role Amazon Bedrock writes invocation logs with."
  type = object({
    data_key_alias          = string
    logs_key_alias          = string
    alerts_key_alias        = string
    alerts_topic            = string
    invocation_log_group    = string
    invocation_logging_role = string
  })

  validation {
    condition = alltrue([
      for alias in [var.names.data_key_alias, var.names.logs_key_alias, var.names.alerts_key_alias] :
      can(regex("^[A-Za-z0-9/_-]{1,250}$", alias)) && !startswith(alias, "aws/") && !startswith(alias, "alias/")
    ])
    error_message = "Each key alias must be 1 to 250 letters, digits, slashes, underscores or hyphens, without the alias/ prefix, and must not start with aws/."
  }

  validation {
    condition     = length(distinct([var.names.data_key_alias, var.names.logs_key_alias, var.names.alerts_key_alias])) == 3
    error_message = "The three key aliases must differ."
  }

  validation {
    condition     = can(regex("^[A-Za-z0-9_-]{1,256}$", var.names.alerts_topic))
    error_message = "alerts_topic must be 1 to 256 letters, digits, underscores or hyphens."
  }

  validation {
    condition     = can(regex("^[.\\-_/#A-Za-z0-9]{1,512}$", var.names.invocation_log_group)) && !startswith(var.names.invocation_log_group, "aws/")
    error_message = "invocation_log_group must be 1 to 512 letters, digits or . - _ / #, and must not start with aws/."
  }

  validation {
    condition     = can(regex("^[A-Za-z0-9+=,.@_-]{1,64}$", var.names.invocation_logging_role))
    error_message = "invocation_logging_role must be 1 to 64 letters, digits or + = , . @ _ -."
  }
}

variable "key_deletion_window_in_days" {
  description = "Days a key waits after it's scheduled for deletion, during which the deletion can be cancelled."
  type        = number
  default     = 30
  nullable    = false

  validation {
    condition     = var.key_deletion_window_in_days >= 7 && var.key_deletion_window_in_days <= 30 && floor(var.key_deletion_window_in_days) == var.key_deletion_window_in_days
    error_message = "key_deletion_window_in_days must be a whole number from 7 to 30."
  }
}

variable "invocation_log_retention_in_days" {
  description = "Days the invocation log group keeps invocation records: 90 unless the installation's contract sets another period."
  type        = number
  default     = 90
  nullable    = false

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.invocation_log_retention_in_days)
    error_message = "invocation_log_retention_in_days must be a period CloudWatch Logs offers, such as 90."
  }
}

variable "role_path" {
  description = "IAM path for the invocation logging role. An account may put its AI roles under their own path."
  type        = string
  default     = "/"
  nullable    = false

  validation {
    condition     = length(var.role_path) <= 512 && can(regex("^(/|/[\\x21-\\x7F]+/)$", var.role_path))
    error_message = "role_path must be / or start and end with a slash, such as /ai/, with printable ASCII between, and hold at most 512 characters."
  }
}

variable "permissions_boundary_arn" {
  description = "Permissions boundary for the invocation logging role, or null for none. The account's apply role may require one on every role it writes."
  type        = string
  nullable    = true

  validation {
    condition     = var.permissions_boundary_arn == null || can(regex("^arn:aws[a-z-]*:iam::([0-9]{12}|aws):policy/.+$", var.permissions_boundary_arn))
    error_message = "permissions_boundary_arn must be an IAM policy ARN or null."
  }
}
