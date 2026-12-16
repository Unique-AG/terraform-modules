variable "regions" {
  description = <<-EOT
    The account's source Regions, keyed by Region code. For each: the application inference profiles to create (keyed by
    profile name, each copying either a system-defined inference profile or a foundation model), the quota increases to
    request, keyed by a label, each from an expected peak above zero, and invocation_logging: the log group and the role Amazon
    Bedrock writes with, from the foundation layer, or null for no setting from this module. Changing a Region to null
    deletes the setting this module made, which turns invocation logging off in that Region.
  EOT
  type = map(object({
    invocation_logging = object({
      log_group_name = string
      role_arn       = string
    })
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
    condition = alltrue([
      for settings in values(var.regions) :
      settings.invocation_logging == null ? true : (
        can(regex("^[.\\-_/#A-Za-z0-9]{1,512}$", settings.invocation_logging.log_group_name)) && !startswith(settings.invocation_logging.log_group_name, "aws/") &&
        can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:role/([\\x21-\\x7F]+/)?[A-Za-z0-9+=,.@_-]{1,64}$", settings.invocation_logging.role_arn))
      )
    ])
    error_message = "Each invocation_logging needs a log_group_name of 1 to 512 letters, digits or . - _ / # that doesn't start with aws/, and a role_arn that is an IAM role ARN."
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
        for profile in values(settings.profiles) : [
          for id in [profile.system_profile_id, profile.model_id] : id == null ? true : can(regex("^[a-zA-Z0-9:.-]+$", id))
        ]
      ]
    ]))
    error_message = "Each system_profile_id and model_id must be an ID such as us.amazon.nova-pro-v1:0, not an ARN."
  }

  validation {
    condition = alltrue(flatten([
      for settings in values(var.regions) : [
        for request in values(settings.quota_requests) :
        can(regex("^[a-zA-Z][a-zA-Z0-9-]{1,62}$", request.service_code)) && can(regex("^[a-zA-Z][a-zA-Z0-9-]{1,127}$", request.quota_code)) && request.expected_peak > 0
      ]
    ]))
    error_message = "Each quota request needs a service code such as bedrock, a quota code such as L-12345678, and an expected peak above zero."
  }
}

variable "quota_headroom" {
  description = "Factor over the expected peak at which quotas are requested, at least 1, such as 1.5 for half as much again."
  type        = number
  default     = 1.5
  nullable    = false

  validation {
    condition     = var.quota_headroom >= 1
    error_message = "quota_headroom must be at least 1, so no quota is requested below the expected peak."
  }
}
