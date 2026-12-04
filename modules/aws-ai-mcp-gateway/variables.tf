variable "name" {
  description = "Name of the gateway. AWS derives the gateway's ID from it, so it's lowercase."
  type        = string

  validation {
    condition     = length(replace(var.name, "-", "")) <= 48 && can(regex("^[0-9a-z]+(-[0-9a-z]+)*$", var.name))
    error_message = "name must be at most 48 lowercase letters or digits, in groups joined by single hyphens."
  }
}

variable "data_key_arn" {
  description = "ARN of the foundation's data key in the gateway's Region, which encrypts the gateway."
  type        = string

  validation {
    condition     = can(regex("^arn:aws[a-z-]*:kms:[a-z0-9-]+:[0-9]{12}:key/[a-f0-9-]{36}$", var.data_key_arn))
    error_message = "data_key_arn must be a KMS key ARN, not an alias."
  }
}

variable "authorizer" {
  description = <<-EOT
    The installation's Zitadel, which signs its users' tokens: the issuer URL exactly as the tokens carry it, the OAuth
    client IDs allowed to call (MCP Hub's), and optionally the audiences a token must carry.
  EOT
  type = object({
    issuer_url        = string
    allowed_clients   = list(string)
    allowed_audiences = optional(list(string), [])
  })

  validation {
    condition     = can(regex("^https://[a-z0-9.-]+(/[A-Za-z0-9._~-]+)*/?$", var.authorizer.issuer_url))
    error_message = "authorizer.issuer_url must be an https URL without a port, query or fragment."
  }

  validation {
    condition     = length(var.authorizer.allowed_clients) > 0 && alltrue([for client in var.authorizer.allowed_clients : can(regex("^[A-Za-z0-9@._-]{1,255}$", client))])
    error_message = "authorizer.allowed_clients must name at least one client ID."
  }

  validation {
    condition     = alltrue([for audience in var.authorizer.allowed_audiences : length(audience) > 0 && length(audience) <= 255])
    error_message = "Each of authorizer.allowed_audiences must be 1 to 255 characters."
  }
}

variable "targets" {
  description = <<-EOT
    The gateway's tools, keyed by target name. Each is a connector this module can authorise, from the approved tool list:
    today only web-search (AgentCore Web Search). parameter_values is the connector configuration's JSON, such as a
    domain list; version pins the connector's version.
  EOT
  type = map(object({
    connector_id       = string
    configuration_name = string
    parameter_values   = optional(string, "{}")
    version            = optional(string)
  }))

  validation {
    condition     = length(var.targets) > 0 && alltrue([for name in keys(var.targets) : can(regex("^([0-9a-zA-Z][-]?){1,100}$", name)) && !endswith(name, "-")])
    error_message = "targets must name at least one target, each 1 to 100 letters or digits, in groups joined by single hyphens."
  }

  validation {
    condition     = alltrue([for target in values(var.targets) : contains(["web-search"], target.connector_id)])
    error_message = "Each target's connector_id must be one this module authorises: web-search."
  }

  validation {
    condition     = alltrue([for target in values(var.targets) : can(jsondecode(target.parameter_values)) && length(target.configuration_name) > 0])
    error_message = "Each target needs a configuration_name, and its parameter_values must be JSON."
  }
}

variable "rate_limits" {
  description = <<-EOT
    The gateway's own limits, below the AWS quotas: requests per minute and connections per second for each target (every
    target must be listed), and for each user, by the token's sub claim.
  EOT
  type = object({
    per_target = map(object({
      requests_per_minute    = number
      connections_per_second = number
    }))
    per_user = object({
      requests_per_minute    = number
      connections_per_second = number
    })
  })

  validation {
    condition = alltrue([
      for limit in concat(values(var.rate_limits.per_target), [var.rate_limits.per_user]) :
      limit.requests_per_minute >= 1 && limit.connections_per_second >= 1 &&
      floor(limit.requests_per_minute) == limit.requests_per_minute && floor(limit.connections_per_second) == limit.connections_per_second
    ])
    error_message = "Every rate must be a whole number of at least 1."
  }

  validation {
    condition     = toset(keys(var.rate_limits.per_target)) == toset(keys(var.targets))
    error_message = "rate_limits.per_target must list every target, and nothing else."
  }
}

variable "service_role_name" {
  description = "Name of the gateway's service role, which calls the targets."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9+=,.@_-]{1,64}$", var.service_role_name))
    error_message = "service_role_name must be 1 to 64 letters, digits or + = , . @ _ -."
  }
}

variable "role_path" {
  description = "IAM path for the service role. An account may put its AI roles under their own path."
  type        = string
  default     = "/"
  nullable    = false

  validation {
    condition     = length(var.role_path) <= 512 && can(regex("^/([A-Za-z0-9+=,.@_-]+/)*$", var.role_path))
    error_message = "role_path must start and end with a slash, such as / or /ai/, and hold at most 512 characters."
  }
}

variable "permissions_boundary_arn" {
  description = "Permissions boundary for the service role, or null for none. The account's apply role may require one on every role it writes."
  type        = string
  nullable    = true

  validation {
    condition     = var.permissions_boundary_arn == null || can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:policy/.+$", var.permissions_boundary_arn))
    error_message = "permissions_boundary_arn must be an IAM policy ARN or null."
  }
}

variable "logs" {
  description = <<-EOT
    Where the gateway's application logs go: a log group under the foundation's logs key, named under /aws/vendedlogs/
    as AgentCore requires, kept 90 days by default as they can hold content; and the name of the log
    delivery (its source and destination).
  EOT
  type = object({
    log_group_name    = string
    logs_key_arn      = string
    delivery_name     = string
    retention_in_days = optional(number, 90)
  })

  validation {
    condition     = startswith(var.logs.log_group_name, "/aws/vendedlogs/") && can(regex("^[.\\-_/#A-Za-z0-9]{1,512}$", var.logs.log_group_name))
    error_message = "logs.log_group_name must start with /aws/vendedlogs/ and hold only letters, digits or . - _ / #."
  }

  validation {
    condition     = can(regex("^arn:aws[a-z-]*:kms:[a-z0-9-]+:[0-9]{12}:key/[a-f0-9-]{36}$", var.logs.logs_key_arn))
    error_message = "logs.logs_key_arn must be a KMS key ARN, not an alias."
  }

  validation {
    condition     = can(regex("^[\\w-]{1,60}$", var.logs.delivery_name))
    error_message = "logs.delivery_name must be 1 to 60 letters, digits, underscores or hyphens."
  }

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.logs.retention_in_days)
    error_message = "logs.retention_in_days must be a period CloudWatch Logs offers, such as 90."
  }
}
