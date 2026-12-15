variable "name" {
  description = "Name of the gateway: at most 48 letters or digits, as AWS allows. AWS derives the gateway's ID from it, so it's lowercase."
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
    condition     = can(regex("^arn:aws[a-z-]*:kms:[a-z0-9-]+:[0-9]{12}:key/(mrk-[a-f0-9]{32}|[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12})$", var.data_key_arn))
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
    condition     = can(regex("^https://[A-Za-z0-9.-]+(:[0-9]{1,5})?(/([A-Za-z0-9._~!$&'()*+,;=:@-]|%[0-9A-Fa-f]{2})+)*/?$", var.authorizer.issuer_url))
    error_message = "authorizer.issuer_url must be an https URL without a query or fragment, as the module adds the discovery path to it."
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
    condition     = length(var.targets) > 0 && alltrue([for name in keys(var.targets) : can(regex("^([0-9a-zA-Z][-]?){1,100}$", name))])
    error_message = "targets must name at least one target, each 1 to 100 letters or digits, each followed by at most one hyphen."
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
    The gateway's own limits, below the AWS quotas: requests per minute, and connections, which count the requests started
    each second plus those still in flight, for each target (every target must be listed), and for each user, by the token's
    sub claim. A rate of 0 blocks the target, or every user.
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
      limit.requests_per_minute >= 0 && limit.requests_per_minute <= 10000000 &&
      limit.connections_per_second >= 0 && limit.connections_per_second <= 10000000 &&
      floor(limit.requests_per_minute) == limit.requests_per_minute && floor(limit.connections_per_second) == limit.connections_per_second
    ])
    error_message = "Every rate must be a whole number from 0 to 10,000,000."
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
    condition     = length(var.role_path) <= 512 && can(regex("^(/|/[\\x21-\\x7F]+/)$", var.role_path))
    error_message = "role_path must be / or start and end with a slash, such as /ai/, with printable ASCII between, and hold at most 512 characters."
  }
}

variable "permissions_boundary_arn" {
  description = "Permissions boundary for the service role, or null for none. The account's apply role may require one on every role it writes."
  type        = string
  nullable    = true

  validation {
    condition     = var.permissions_boundary_arn == null || can(regex("^arn:aws[a-z-]*:iam::([0-9]{12}|aws):policy/.+$", var.permissions_boundary_arn))
    error_message = "permissions_boundary_arn must be an IAM policy ARN or null."
  }
}

