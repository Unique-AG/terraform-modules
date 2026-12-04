variable "autoscale_configuration" {
  description = "Configuration for the autoscale configuration"
  type = object({
    min_capacity = optional(number, 1)
    max_capacity = optional(number, 10)
  })
  default = {
    min_capacity = 1
    max_capacity = 10
  }

  validation {
    condition     = var.autoscale_configuration.min_capacity >= 0
    error_message = "The min_capacity must be at least 0."
  }

  validation {
    condition     = var.autoscale_configuration.max_capacity <= 125
    error_message = "The max_capacity must be at most 125."
  }

  validation {
    condition     = var.autoscale_configuration.max_capacity > var.autoscale_configuration.min_capacity
    error_message = "The max_capacity must be greater than min_capacity."
  }
}

variable "explicit_name" {
  description = "Name for the Gateway if <name_prefix>-appgw is not desired."
  type        = string
  default     = null
}

variable "frontend_port" {
  description = "Settings for the frontend port."
  type = object({
    explicit_name = optional(string)
    port          = optional(number, 80)
  })
  default = {}

  validation {
    condition     = var.frontend_port.port >= 1 && var.frontend_port.port <= 65535
    error_message = "The port must be between 1 and 65535."
  }
}

variable "gateway_ip_configuration" {
  description = "Defines which subnet the Application Gateway will be deployed in and under which name."
  type = object({
    explicit_name      = optional(string)
    subnet_resource_id = string
  })

  validation {
    condition     = can(regex("^/subscriptions/.+/resourceGroups/.+/providers/Microsoft.Network/virtualNetworks/.+/subnets/.+$", var.gateway_ip_configuration.subnet_resource_id))
    error_message = "The subnet_resource_id must be a valid Azure subnet resource ID."
  }
}

variable "global_request_buffering_enabled" {
  description = "Enable request buffering, setting it to false is incompatible with WAF_v2 SKU. Refer to https://learn.microsoft.com/en-us/azure/application-gateway/proxy-buffers#request-buffer to understand the implications."
  type        = bool
  default     = true

  validation {
    condition     = var.global_request_buffering_enabled == true || var.sku.tier != "WAF_v2"
    error_message = "Request buffering cannot be disabled when using WAF_v2 SKU."
  }
}

variable "global_response_buffering_enabled" {
  description = "Enable response buffering, refer to https://learn.microsoft.com/en-us/azure/application-gateway/proxy-buffers#response-buffer to understand the implications. Defaults to false to support Unique AI server-sent events."
  type        = bool
  default     = false
}

variable "monitor_diagnostic_setting" {
  description = "Configuration for the application gateway diagnostic setting"
  type = object({
    explicit_name                  = optional(string)
    log_analytics_destination_type = optional(string, "AzureDiagnostics")
    log_analytics_workspace_id     = string
    enabled_log = optional(list(object({
      category_group = string
    })), [{ category_group = "allLogs" }])
  })
  default = null

  validation {
    condition = (
      var.monitor_diagnostic_setting == null
      || var.monitor_diagnostic_setting.log_analytics_destination_type == null
      || contains(["AzureDiagnostics", "Dedicated"], var.monitor_diagnostic_setting.log_analytics_destination_type)
    )
    error_message = "monitor_diagnostic_setting.log_analytics_destination_type must be either AzureDiagnostics or Dedicated."
  }
}

variable "name_prefix" {
  description = "Prefix for naming resources"
  type        = string
  validation {
    condition     = length(var.name_prefix) > 0 && length(var.name_prefix) <= 20
    error_message = "The name_prefix must be between 1 and 20 characters long."
  }
}

variable "private_frontend_ip_configuration" {
  description = <<-EOT
    Configuration for the frontend_ip_configuration that leverages a private IP address.

    - `private_ip_address`: literal IPv4 (e.g. "10.0.0.5"). Required when `address_allocation = "Static"`; must be null when `address_allocation = "Dynamic"`.
    - `address_allocation`: "Static" (default) or "Dynamic". For Dynamic, Azure assigns an IP from the subnet — read it back via the Azure API after apply; the module does not expose it as an output.
    - `is_active_http_listener`: only meaningful in dual-stack (both public and private set). Exactly one of public/private must be `true`. In private-only mode this flag is ignored (private is the only frontend).
  EOT
  type = object({
    explicit_name           = optional(string)
    private_ip_address      = optional(string)
    address_allocation      = optional(string, "Static")
    subnet_resource_id      = string
    is_active_http_listener = optional(bool, false)
  })
  default = null

  validation {
    condition = (
      var.private_frontend_ip_configuration == null
      || contains(["Static", "Dynamic"], var.private_frontend_ip_configuration.address_allocation)
    )
    error_message = "private_frontend_ip_configuration.address_allocation must be either 'Static' or 'Dynamic'."
  }

  validation {
    condition = (
      var.private_frontend_ip_configuration == null
      || var.private_frontend_ip_configuration.private_ip_address == null
      || can(cidrhost(format("%s/32", var.private_frontend_ip_configuration.private_ip_address), 0))
    )
    error_message = "private_frontend_ip_configuration.private_ip_address must be a valid IPv4 address when provided."
  }

  validation {
    condition = (
      var.private_frontend_ip_configuration == null
      || can(regex("^/subscriptions/.+/resourceGroups/.+/providers/Microsoft.Network/virtualNetworks/.+/subnets/.+$", var.private_frontend_ip_configuration.subnet_resource_id))
    )
    error_message = "private_frontend_ip_configuration.subnet_resource_id must be a valid Azure subnet resource ID."
  }
}

variable "public_frontend_ip_configuration" {
  description = <<-EOT
    Configuration for the frontend_ip_configuration that leverages a public IP address.

    Set to `null` to deploy a **private-only** Application Gateway. Requires the subscription to have `Microsoft.Network/EnableApplicationGatewayNetworkIsolation` registered, Standard_v2 or WAF_v2 SKU, the AppGW subnet delegated to `Microsoft.Network/applicationGateways`, and a `private_frontend_ip_configuration`. See examples/private-only/README.md for prerequisites.
  EOT
  type = object({
    explicit_name           = optional(string)
    ip_address_resource_id  = string
    is_active_http_listener = optional(bool, true)
  })
  default = null

  validation {
    condition = (
      var.public_frontend_ip_configuration == null
      || can(regex("^/subscriptions/.+/resourceGroups/.+/providers/Microsoft.Network/publicIPAddresses/.+$", var.public_frontend_ip_configuration.ip_address_resource_id))
    )
    error_message = "public_frontend_ip_configuration.ip_address_resource_id must be a valid Azure public IP address resource ID."
  }
}

variable "resource_group" {
  description = "The resource group to deploy the gateway to."
  type = object({
    name     = string
    location = string
  })

  validation {
    condition     = length(var.resource_group.name) > 0 && length(var.resource_group.name) <= 90
    error_message = "The resource group name must be between 1 and 90 characters long."
  }

  validation {
    condition     = can(regex("^[a-zA-Z0-9._-]+$", var.resource_group.name))
    error_message = "The resource group name can only contain alphanumeric characters, periods, underscores, and hyphens."
  }
}

variable "sku" {
  description = "The SKU of the gateway"
  type = object({
    name = string
    tier = string
  })
  default = {
    name = "Standard_v2"
    tier = "Standard_v2"
  }

  validation {
    condition = contains([
      "Standard_Small", "Standard_Medium", "Standard_Large",
      "Standard_v2", "WAF_Medium", "WAF_Large", "WAF_v2"
    ], var.sku.name)
    error_message = "The SKU name must be one of: Standard_Small, Standard_Medium, Standard_Large, Standard_v2, WAF_Medium, WAF_Large, WAF_v2."
  }

  validation {
    condition = contains([
      "Standard", "Standard_v2", "WAF", "WAF_v2"
    ], var.sku.tier)
    error_message = "The SKU tier must be one of: Standard, Standard_v2, WAF, WAF_v2."
  }

  validation {
    condition = (
      (var.sku.tier == "Standard" && contains(["Standard_Small", "Standard_Medium", "Standard_Large"], var.sku.name)) ||
      (var.sku.tier == "Standard_v2" && var.sku.name == "Standard_v2") ||
      (var.sku.tier == "WAF" && contains(["WAF_Medium", "WAF_Large"], var.sku.name)) ||
      (var.sku.tier == "WAF_v2" && var.sku.name == "WAF_v2")
    )
    error_message = "The SKU name and tier combination is invalid."
  }
}

variable "ssl_policy" {
  description = "SSL policy configuration. A 'Predefined' policy needs name. A 'Custom' or 'CustomV2' policy needs min_protocol_version ('TLSv1_2' or 'TLSv1_3', the module does not allow TLS 1.0 and TLS 1.1) and ignores name. Only 'CustomV2' supports min_protocol_version 'TLSv1_3'. Azure adds the TLS 1.3 cipher suites to a 'CustomV2' policy by default, so cipher_suites lists only the TLS 1.2 suites and can stay unset for 'TLSv1_3'."
  type = object({
    name                 = optional(string)
    type                 = string
    min_protocol_version = optional(string)
    cipher_suites        = optional(list(string))
  })
  default = {
    name = "AppGwSslPolicy20220101S"
    type = "Predefined"
  }
  nullable = false

  validation {
    condition     = contains(["Predefined", "Custom", "CustomV2"], var.ssl_policy.type)
    error_message = "The ssl_policy.type must be 'Predefined', 'Custom' or 'CustomV2'."
  }

  validation {
    condition     = var.ssl_policy.type != "Predefined" || var.ssl_policy.name != null
    error_message = "A 'Predefined' ssl_policy needs ssl_policy.name."
  }

  validation {
    condition     = var.ssl_policy.type == "Predefined" || var.ssl_policy.min_protocol_version != null
    error_message = "A 'Custom' or 'CustomV2' ssl_policy needs ssl_policy.min_protocol_version."
  }

  validation {
    condition = (
      var.ssl_policy.min_protocol_version == null
      ? true
      : contains(["TLSv1_2", "TLSv1_3"], var.ssl_policy.min_protocol_version)
    )
    error_message = "The ssl_policy.min_protocol_version must be 'TLSv1_2' or 'TLSv1_3'. The module does not allow TLS 1.0 and TLS 1.1."
  }

  validation {
    condition     = var.ssl_policy.min_protocol_version != "TLSv1_3" || var.ssl_policy.type == "CustomV2"
    error_message = "Only a 'CustomV2' ssl_policy supports min_protocol_version 'TLSv1_3'."
  }
}

variable "tags" {
  description = "Tags to apply to resources."
  type        = map(string)
}

variable "application_gateway_tags" {
  description = "Additional tags that apply only to the application gateway. These will be merged with the general tags variable."
  type        = map(string)
  default     = {}
}

variable "waf_policy_settings" {
  description = "The mode of the firewall policy (Prevention or Detection)"
  type = object({
    explicit_name               = optional(string)
    file_upload_enforcement     = optional(bool, true)
    file_upload_limit_in_mb     = optional(number, 4000)
    max_request_body_size_in_kb = optional(number, 2000)
    mode                        = optional(string, "Prevention")
    request_body_check          = optional(bool, true)
    request_body_enforcement    = optional(bool, true)
  })
  default = {
    file_upload_enforcement     = true
    file_upload_limit_in_mb     = 4000
    max_request_body_size_in_kb = 2000
    mode                        = "Prevention"
    request_body_check          = true
    request_body_enforcement    = true
  }
}

variable "waf_custom_rules_allowed_ips" {
  description = "List of IP addresses or ranges which are allowed to pass the WAF. An empty list means all IPs are allowed."
  type        = list(string)
  default     = []
}

variable "waf_custom_rules_allowed_https_challenges" {
  description = "Allow HTTP-01 challenges e.g.from Let's Encrypt."
  type        = bool
  default     = true
}

variable "waf_custom_rules_allowed_regions" {
  description = "GeoMatch filtering by country/region. Set to null to disable. When set, traffic not from the listed region_codes is blocked. unknown_included (default: false) adds ZZ (unmapped IPs) to the allow list — enable only if false positives from unmapped IPs are a concern. Reference: https://learn.microsoft.com/en-us/azure/web-application-firewall/ag/geomatch-custom-rules"
  type = object({
    region_codes     = list(string)
    unknown_included = optional(bool, false)
  })
  default = null

  validation {
    condition     = var.waf_custom_rules_allowed_regions == null || length(var.waf_custom_rules_allowed_regions.region_codes) > 0
    error_message = "region_codes must be non-empty when waf_custom_rules_allowed_regions is set. Use null to disable geomatch filtering."
  }

  validation {
    condition = var.waf_custom_rules_allowed_regions == null || alltrue([
      for code in var.waf_custom_rules_allowed_regions.region_codes :
      can(regex("^[A-Z]{2}$", code))
    ])
    error_message = "Each region code must be a valid ISO 3166-1 alpha-2 code (two uppercase letters), e.g. CH, DE, US."
  }
}

variable "waf_custom_rules_blocked_headers" {
  description = "List of header names to block (case-insensitive matching). Requests containing any of these headers will be blocked to prevent header-based probing/misrouting. Set to [] to disable."
  type        = list(string)
  default     = ["x-service-id"]
}

variable "waf_custom_rules_allowed_monitoring_agents" {
  description = "Allow monitoring agents to probe services."
  type = object({
    request_header_user_agent = string
    probe_path_equals         = list(string)
  })
  default = {
    request_header_user_agent = "Better Stack Better Uptime Bot Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36"
    probe_path_equals         = ["/probe", "/chat/api/health", "/knowledge-upload/api/health", "/sidebar/browser", "/debug/ready", "/", "/browser", "/chat/probe", "/ingestion/probe", "/api/probe", "/scope-management/probe", "/health", "/uptime"]
  }
}

variable "waf_custom_rules_allowed_hosts" {
  description = "Allow monitoring agents to probe services."
  type = object({
    request_header_host = string
    host_contains       = list(string)
  })
  default = {
    request_header_host = "host"
    host_contains       = ["kubernetes.default.svc"]
  }
}

variable "waf_custom_rules_allowed_ips_sensitive_paths" {
  description = "Only allow certain IP matches to access selected paths. Passing no IP means all requests get blocked for these paths. Pass 0.0.0.0/0 to allow all IPs for the routes. The default blocks touchy routes as we ship secure by default."
  type = map(object({
    ip_allow_list    = list(string)
    path_begin_withs = list(string)
  }))
  default = {}
}

variable "waf_custom_rules_exempted_uris" {
  # Unblock Ingestion Upload if the max request body size is greater than 2000KB.
  # This rule allows requests to bypass managed rule body size checks.
  # The rule is evaluated AFTER block rules (IP restrictions, blocked headers) to prevent security bypasses.
  # When an Allow rule matches, subsequent WAF rules are not evaluated.

  description = "The request URIs that are exempted from further checks. This is a workaround to allowlist certain URLs to bypass further blocking checks (in this case the body size)."
  type        = list(string)
  default = [
    # ‼️ Each line must have a use case rationale ‼️
    /**
    * Unblocks Ingestion Upload if the max request body size is greater than 2000KB (in this case here text ingestions with large bodies).
    * Currently Unique AI does not use multi-part uploads, therefore we must allow large body uploads for ingestion as the WAF limits otherwise block the request.
    * https://stackoverflow.com/questions/70975624/azure-web-application-firewall-waf-not-diferentiating-file-uploads-from-normal/72184077#72184077
    * https://learn.microsoft.com/en-us/azure/web-application-firewall/ag/application-gateway-waf-request-size-limits
    */
    "/ingestion/v1/content", #
    /**
    * Unblocks Ingestion Upload if the max request body size is greater than 2000KB (in this case large bodies getting _streamed_ into the backing blob storage).
    * Currently Unique AI does not use multi-part uploads, therefore we must allow large body uploads for ingestion as the WAF limits otherwise block the request.
    * https://stackoverflow.com/questions/70975624/azure-web-application-firewall-waf-not-diferentiating-file-uploads-from-normal/72184077#72184077
    * https://learn.microsoft.com/en-us/azure/web-application-firewall/ag/application-gateway-waf-request-size-limits
    */
    "/scoped/ingestion/upload", # Currently Unique AI does not use multi-part uploads, therefore we must allow large body uploads for ingestion as the WAF limits otherwise block the request.
    /**
    * Internal reference for mitigation: UN-12893
    */
    "/scim",
    /**
    * Reflector (Conduct) artifact chunk uploads (/html-store/<session>/chunk) carry binary bodies whose
    * byte sequences false-positive OWASP CRS 930100 (path traversal) and 944240 (Java deserialization),
    * tripping the anomaly score (949110) and returning 403. Azure WAF exclusions cannot target the raw
    * request body nor match on URI, so the path must bypass managed rules entirely.
    * Internal reference for mitigation: UN-23412
    */
    "/html-store/",
    /**
    * OpenAI proxy sends the whole conversation on every call. Bodies grow past the Azure WAF maximum of
    * 2000 KB (max_request_body_size_in_kb cannot be set higher; enforcement stays on for every
    * other path). Same Allow-rule bypass as the ingestion uploads above.
    * Internal reference: UN-26078
    */
    "/public/chat/openai-proxy",
  ]
}


variable "waf_managed_rules" {
  description = "Default configuration for managed rules."
  type = object({
    owasp_rules = optional(list(
      object({
        rule_group_name = string
        rules = list(
          object({
            id      = string
            action  = optional(string, "AnomalyScoring")
            enabled = optional(bool, false)
          })
        )
      })
    ))
    bot_rules = optional(list(
      object({
        rule_group_name = string
        rules = list(
          object({
            id      = string
            action  = optional(string, "AnomalyScoring")
            enabled = optional(bool, false)
          })
        )
      })
    ))
    exclusions = optional(list(
      object({
        match_variable          = string
        selector_match_operator = string
        selector                = string
        excluded_rule_set = optional(object({
          type            = string
          version         = string
          excluded_rules  = optional(list(string), null)
          rule_group_name = string
        }), null)
      })
    ))
  })
  default = {
    owasp_rules = [
      {
        rule_group_name = "REQUEST-913-SCANNER-DETECTION"
        rules           = [{ id = "913101" }]
      },
      {
        rule_group_name = "REQUEST-920-PROTOCOL-ENFORCEMENT"
        rules           = [{ id = "920230" }, { id = "920271" }, { id = "920300" }, { id = "920320" }, { id = "920420" }]
      },
      {
        rule_group_name = "REQUEST-931-APPLICATION-ATTACK-RFI"
        rules           = [{ id = "931130" }]
      },
      {
        rule_group_name = "REQUEST-932-APPLICATION-ATTACK-RCE"
        rules           = [{ id = "932100" }, { id = "932105" }, { id = "932115" }, { id = "932130" }]
      },
      {
        rule_group_name = "REQUEST-933-APPLICATION-ATTACK-PHP"
        rules           = [{ id = "933160" }]
      },
      {
        rule_group_name = "REQUEST-942-APPLICATION-ATTACK-SQLI"
        rules = [
          { id = "942100" },
          { id = "942110" },
          { id = "942130" },
          { id = "942150" },
          { id = "942190" },
          { id = "942200" },
          { id = "942260" },
          { id = "942330" },
          { id = "942340" },
          { id = "942370" },
          { id = "942380" },
          { id = "942410" },
          { id = "942430" },
          { id = "942440" },
          { id = "942450" }
        ]
      }
    ]
    bot_rules = [
      {
        rule_group_name = "UnknownBots"
        rules = [
          {
            id      = "300300"
            action  = "Log"
            enabled = false
          },
          {
            id      = "300700"
            action  = "Log"
            enabled = false
          }
        ]
      }
    ]
    exclusions = [
      {
        match_variable          = "RequestArgNames"
        selector                = "variables.input.favicon,variables.input.logoHeader,variables.input.logoNavbar"
        selector_match_operator = "EqualsAny"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          excluded_rules  = ["941130", "941170"]
          rule_group_name = "REQUEST-941-APPLICATION-ATTACK-XSS"
        }
      },
      {
        match_variable          = "RequestArgNames"
        selector                = "variables.input.text,variables.text,messages.content,text"
        selector_match_operator = "EqualsAny"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          rule_group_name = "REQUEST-941-APPLICATION-ATTACK-XSS"
        }
      },
      {
        match_variable          = "RequestArgNames"
        selector                = "variables.input.text,variables.text,messages.content,text"
        selector_match_operator = "EqualsAny"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          rule_group_name = "REQUEST-921-PROTOCOL-ATTACK"
        }
      },
      {
        match_variable          = "RequestArgNames"
        selector                = "variables.input.text,variables.text,variables.input.modules.upsert.create.configuration.systemPromptSearch"
        selector_match_operator = "EqualsAny"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          rule_group_name = "REQUEST-942-APPLICATION-ATTACK-SQLI"
        }
      },
      {
        match_variable          = "RequestArgNames"
        selector                = "variables.input.text,variables.text,variables.input.modules.upsert.create.configuration.systemPromptSearch"
        selector_match_operator = "EqualsAny"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          rule_group_name = "REQUEST-932-APPLICATION-ATTACK-RCE"
        }
      },
      {
        match_variable          = "RequestArgNames"
        selector                = "variables.input.text,variables.text,variables.input.modules.upsert.create.configuration.systemPromptSearch"
        selector_match_operator = "EqualsAny"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          rule_group_name = "REQUEST-933-APPLICATION-ATTACK-PHP"
        }
      },
      {
        match_variable          = "RequestCookieNames"
        selector                = "__Secure-next-auth.session-token"
        selector_match_operator = "EqualsAny"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          rule_group_name = "REQUEST-941-APPLICATION-ATTACK-XSS"
        }
      },
      {
        match_variable          = "RequestCookieNames"
        selector                = "__Secure-next-auth.session-token"
        selector_match_operator = "EqualsAny"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          rule_group_name = "REQUEST-942-APPLICATION-ATTACK-SQLI"
        }
      },
      {
        match_variable          = "RequestCookieNames"
        selector                = "__Secure-next-auth.session-token"
        selector_match_operator = "EqualsAny"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          rule_group_name = "REQUEST-930-APPLICATION-ATTACK-LFI"
        }
      },
      {
        match_variable          = "RequestArgNames"
        selector                = "variables.input.text,variables.text,messages.content,text"
        selector_match_operator = "EqualsAny"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          rule_group_name = "REQUEST-930-APPLICATION-ATTACK-LFI"
        }
      },
      # Chat and agent payloads quote Java class names, stack traces, and source CRS 944
      # scores those as critical (5) and 949110 blocks once the anomaly score reaches 5.
      # Whole group on the chat fields; 944110 only on the User-Agent header so
      # the rule still applies to other headers and to non-chat arguments.
      {
        match_variable          = "RequestArgNames"
        selector                = "variables.input.text,variables.text,messages.content,text"
        selector_match_operator = "EqualsAny"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          rule_group_name = "REQUEST-944-APPLICATION-ATTACK-JAVA"
        }
      },
      # Parsed JSON nests past the exact name messages.content (messages.content.text,
      # tool-call arguments). StartsWith covers those without listing each path.
      {
        match_variable          = "RequestArgNames"
        selector                = "messages."
        selector_match_operator = "StartsWith"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          rule_group_name = "REQUEST-944-APPLICATION-ATTACK-JAVA"
        }
      },
      {
        match_variable          = "RequestHeaderValues"
        selector                = "User-Agent"
        selector_match_operator = "Equals"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          excluded_rules  = ["944110"]
          rule_group_name = "REQUEST-944-APPLICATION-ATTACK-JAVA"
        }
      },
      {
        match_variable          = "RequestCookieNames"
        selector                = "__Host-uniqueid.useragent"
        selector_match_operator = "EqualsAny"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          rule_group_name = "REQUEST-941-APPLICATION-ATTACK-XSS"
        }
      },
      {
        match_variable          = "RequestCookieNames"
        selector                = "__Host-uniqueid.useragent"
        selector_match_operator = "EqualsAny"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          rule_group_name = "REQUEST-942-APPLICATION-ATTACK-SQLI"
        }
      },
      # MCP Hub OAuth dynamic client registration (RFC 7591) sends redirect_uris with
      # http://127.0.0.1:<port> for VS Code and other external MCP clients. OWASP CRS
      # 931100 false-positives on that JSON field (RFI: URL parameter using IP address).
      {
        match_variable          = "RequestArgNames"
        selector                = "redirect_uris"
        selector_match_operator = "Equals"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          excluded_rules  = ["931100"]
          rule_group_name = "REQUEST-931-APPLICATION-ATTACK-RFI"
        }
      },
      # MCP Hub OAuth authorization endpoint (/authorize) receives redirect_uri (singular)
      # as a query parameter with http://127.0.0.1:<port> from VS Code and other external
      # MCP clients. Same OWASP CRS 931100 false-positive (RFI: URL parameter using IP address).
      {
        match_variable          = "RequestArgNames"
        selector                = "redirect_uri"
        selector_match_operator = "Equals"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          excluded_rules  = ["931100"]
          rule_group_name = "REQUEST-931-APPLICATION-ATTACK-RFI"
        }
      },
      # The WebSearch tool configuration (UN-21235, unique.ai 2026.29+) nests a literal
      # `xhtml` key under crawlerConfig.contentTypes in space create/update mutations.
      # OWASP CRS 941130 (XSS attribute vector) matches that key in ARGS_NAMES and blocks
      # the whole request. Must be RequestArgKeys, not RequestArgNames: the match is on
      # the argument NAME itself, and Names-exclusions only exempt argument values.
      # EndsWith covers every mutation path the key appears under (modules.create.…,
      # modules.upsert.create.…, modules.upsert.update.…).
      {
        match_variable          = "RequestArgKeys"
        selector                = "crawlerConfig.contentTypes.xhtml"
        selector_match_operator = "EndsWith"
        excluded_rule_set = {
          type            = "OWASP"
          version         = "3.2"
          excluded_rules  = ["941130"]
          rule_group_name = "REQUEST-941-APPLICATION-ATTACK-XSS"
        }
      }
    ]
  }
}

variable "trusted_root_certificates" {
  description = "Configuration for trusted root certificates (e.g., for private CAs). Each certificate will be uploaded to the Application Gateway and can be referenced in backend HTTP settings."
  type = list(object({
    name             = string
    certificate_path = string
  }))
  default = []

  validation {
    condition = alltrue([
      for cert in var.trusted_root_certificates :
      length(cert.name) > 0 && length(cert.name) <= 80
    ])
    error_message = "Each trusted root certificate name must be between 1 and 80 characters long."
  }

  validation {
    condition = alltrue([
      for cert in var.trusted_root_certificates :
      can(regex("\\.(cer|crt|pem)$", cert.certificate_path))
    ])
    error_message = "Certificate file must have a .cer, .crt, or .pem extension."
  }
}

variable "zones" {
  description = "Specifies a list of Availability Zones in which this Application Gateway should be located. Changing this forces a new Application Gateway to be created."
  type        = list(string)
  default     = null
}

variable "metric_alerts" {
  description = "Map of metric alerts to create for the Application Gateway. Defaults to none. Gateway 5xx errors are alerted on via Kong Prometheus metrics instead (UN-22295)."
  type = map(object({
    name                     = string
    description              = optional(string, "")
    severity                 = optional(number, 3)
    frequency                = optional(string, "PT5M")
    window_size              = optional(string, "PT15M")
    enabled                  = optional(bool, true)
    auto_mitigate            = optional(bool, true)
    target_resource_type     = optional(string, null)
    target_resource_location = optional(string, null)

    # Static criteria (one of criteria, dynamic_criteria, or application_insights_web_test_location_availability_criteria must be specified)
    criteria = optional(object({
      metric_namespace       = optional(string, "microsoft.network/applicationgateways")
      metric_name            = string
      aggregation            = string
      operator               = string
      threshold              = number
      skip_metric_validation = optional(bool, false)
      dimension = optional(list(object({
        name     = string
        operator = string # Include, Exclude, StartsWith
        values   = list(string)
      })), [])
    }))

    # Dynamic criteria (alternative to static criteria)
    dynamic_criteria = optional(object({
      metric_namespace         = optional(string, "microsoft.network/applicationgateways")
      metric_name              = string
      aggregation              = string
      operator                 = string
      alert_sensitivity        = optional(string, "Medium")
      evaluation_total_count   = optional(number, 4)
      evaluation_failure_count = optional(number, 4)
      ignore_data_before       = optional(string, null)
      skip_metric_validation   = optional(bool, false)
      dimension = optional(list(object({
        name     = string
        operator = string # Include, Exclude, StartsWith
        values   = list(string)
      })), [])
    }))

    # Application Insights web test location availability criteria (alternative to other criteria types)
    application_insights_web_test_location_availability_criteria = optional(object({
      web_test_id           = string
      component_id          = string
      failed_location_count = number
    }))

    # Actions configuration
    actions = optional(list(object({
      action_group_id    = string
      webhook_properties = optional(map(string), {})
    })), [])

    # Backward compatibility - will be deprecated in favor of actions
    action_group_ids = optional(list(string), [])
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in var.metric_alerts :
      (v.criteria != null && v.dynamic_criteria == null && v.application_insights_web_test_location_availability_criteria == null) ||
      (v.criteria == null && v.dynamic_criteria != null && v.application_insights_web_test_location_availability_criteria == null) ||
      (v.criteria == null && v.dynamic_criteria == null && v.application_insights_web_test_location_availability_criteria != null)
    ])
    error_message = "Each metric alert must specify exactly one of 'criteria', 'dynamic_criteria', or 'application_insights_web_test_location_availability_criteria'."
  }

  validation {
    condition = alltrue([
      for k, v in var.metric_alerts :
      contains([0, 1, 2, 3, 4], v.severity)
    ])
    error_message = "Severity must be one of: 0 (Critical), 1 (Error), 2 (Warning), 3 (Informational), 4 (Verbose)."
  }

  validation {
    condition = alltrue([
      for k, v in var.metric_alerts :
      contains(["PT1M", "PT5M", "PT15M", "PT30M", "PT1H"], v.frequency)
    ])
    error_message = "Frequency must be one of: PT1M, PT5M, PT15M, PT30M, PT1H."
  }

  validation {
    condition = alltrue([
      for k, v in var.metric_alerts :
      contains(["PT1M", "PT5M", "PT15M", "PT30M", "PT1H", "PT6H", "PT12H", "P1D"], v.window_size)
    ])
    error_message = "Window size must be one of: PT1M, PT5M, PT15M, PT30M, PT1H, PT6H, PT12H, P1D and must be greater than frequency."
  }
}

variable "metric_alerts_external_action_group_ids" {
  description = "List of external Action Group IDs to apply to all metric alerts that do not explicitly define actions or action_group_ids. If an alert defines actions or action_group_ids, those take precedence."
  type        = list(string)
  default     = []
}
