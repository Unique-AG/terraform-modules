variable "oidc_issuer_url" {
  description = "OIDC issuer of the caller's Kubernetes cluster, exactly as the cluster reports it (an AKS issuer ends in a slash). STS matches it against the token's iss claim."
  type        = string
  nullable    = false

  validation {
    condition     = length(var.oidc_issuer_url) <= 255 && can(regex("^https://[A-Za-z0-9.-]+(/([A-Za-z0-9._~!$&'()*+,;=:@-]|%[0-9A-Fa-f]{2})+)*/?$", var.oidc_issuer_url))
    error_message = "oidc_issuer_url must be an https:// URL of at most 255 characters with a host and an optional path, and no port, query or fragment."
  }
}

variable "source_ip_cidrs" {
  description = "Egress addresses of the caller's installation, as CIDR blocks in canonical form (lowercase, no host bits), each once and no wider than /8 (IPv4) or /32 (IPv6). Both roles are assumed and used only from these addresses."
  type        = list(string)
  nullable    = false

  validation {
    condition     = length(var.source_ip_cidrs) > 0
    error_message = "source_ip_cidrs needs at least one CIDR block."
  }

  validation {
    condition     = alltrue([for cidr in var.source_ip_cidrs : can(cidrhost(cidr, 0)) && cidr == cidrsubnet(cidr, 0, 0)])
    error_message = "Each source_ip_cidrs entry must be a CIDR block in its canonical form, such as 203.0.113.10/32."
  }

  validation {
    condition     = alltrue([for cidr in var.source_ip_cidrs : try(tonumber(split("/", cidr)[1]), 0) >= (strcontains(cidr, ":") ? 32 : 8)])
    error_message = "source_ip_cidrs entries must be no wider than /8 (IPv4) or /32 (IPv6); 0.0.0.0/0 would admit any caller."
  }

  validation {
    condition     = length(distinct(var.source_ip_cidrs)) == length(var.source_ip_cidrs)
    error_message = "source_ip_cidrs must not repeat a CIDR block."
  }
}

variable "gateway" {
  description = "The gateway role the model gateway (LiteLLM) assumes: its name, the Kubernetes service account as namespace:name, and the source Regions, each once, whose application inference profiles it may invoke."
  type = object({
    role_name       = string
    service_account = string
    source_regions  = list(string)
  })
  nullable = false

  validation {
    condition     = can(regex("^[A-Za-z0-9+=,.@_-]{1,64}$", var.gateway.role_name))
    error_message = "gateway.role_name must be a valid IAM role name of 1 to 64 characters."
  }

  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9]*[a-z0-9])?:[a-z0-9]([-a-z0-9.]*[a-z0-9])?$", var.gateway.service_account))
    error_message = "gateway.service_account must be namespace:name, such as system:litellm, with no wildcard."
  }

  validation {
    condition     = length(var.gateway.source_regions) > 0 && length(distinct(var.gateway.source_regions)) == length(var.gateway.source_regions)
    error_message = "gateway.source_regions needs at least one Region and no repeats."
  }

  validation {
    condition     = alltrue([for region in var.gateway.source_regions : can(regex("^[a-z]{2,4}(-[a-z]+)+-[0-9]+$", region))])
    error_message = "Each gateway.source_regions entry must be a Region code, such as us-east-1."
  }
}

variable "search" {
  description = "The search role the search proxy assumes to call AgentCore Web Search: its name, the Kubernetes service account as namespace:name, which must differ from the gateway's, and the Regions, each once, it may search in."
  type = object({
    role_name       = string
    service_account = string
    regions         = list(string)
  })
  nullable = false

  validation {
    condition     = can(regex("^[A-Za-z0-9+=,.@_-]{1,64}$", var.search.role_name))
    error_message = "search.role_name must be a valid IAM role name of 1 to 64 characters."
  }

  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9]*[a-z0-9])?:[a-z0-9]([-a-z0-9.]*[a-z0-9])?$", var.search.service_account))
    error_message = "search.service_account must be namespace:name, such as chat:search-proxy, with no wildcard."
  }

  validation {
    condition     = length(var.search.regions) > 0 && length(distinct(var.search.regions)) == length(var.search.regions)
    error_message = "search.regions needs at least one Region and no repeats."
  }

  validation {
    condition     = alltrue([for region in var.search.regions : can(regex("^[a-z]{2,4}(-[a-z]+)+-[0-9]+$", region))])
    error_message = "Each search.regions entry must be a Region code, such as us-east-1."
  }

  validation {
    condition     = lower(var.search.role_name) != lower(var.gateway.role_name)
    error_message = "search.role_name and gateway.role_name must differ, ignoring case, as IAM role names do."
  }

  validation {
    condition     = var.search.service_account != var.gateway.service_account
    error_message = "search.service_account and gateway.service_account must differ, so one workload can't assume both roles."
  }
}

variable "permissions_boundary_arn" {
  description = "Permissions boundary for both roles, or null for none. The account's apply role may require one on every role it writes."
  type        = string
  nullable    = true

  validation {
    condition     = var.permissions_boundary_arn == null || can(regex("^arn:aws[a-z-]*:iam::([0-9]{12}|aws):policy/.+$", var.permissions_boundary_arn))
    error_message = "permissions_boundary_arn must be an IAM policy ARN or null."
  }
}

variable "role_path" {
  description = "IAM path for both roles. An account may put its AI roles under their own path, apart from its other roles."
  type        = string
  default     = "/"
  nullable    = false

  validation {
    condition     = length(var.role_path) <= 512 && can(regex("^(/|/[\\x21-\\x7F]+/)$", var.role_path))
    error_message = "role_path must be / or start and end with a slash, such as /ai/, with printable ASCII between, and hold at most 512 characters."
  }
}
