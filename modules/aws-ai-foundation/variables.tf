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
  description = "Names from the naming module: the alias of each key without the alias/ prefix, and the alert topic's name."
  type = object({
    data_key_alias   = string
    logs_key_alias   = string
    alerts_key_alias = string
    alerts_topic     = string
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
}

variable "alert_publishers" {
  description = "AWS services that publish to the alert topic: cloudwatch for alarms, budgets for budget notifications and actions."
  type        = set(string)

  validation {
    condition     = length(var.alert_publishers) > 0 && alltrue([for publisher in var.alert_publishers : contains(["cloudwatch", "budgets"], publisher)])
    error_message = "alert_publishers must name at least one of cloudwatch and budgets, and nothing else."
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
