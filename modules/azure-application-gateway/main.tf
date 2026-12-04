locals {
  waf_enabled = var.sku.tier == "WAF_v2"

  has_public_frontend  = var.public_frontend_ip_configuration != null
  has_private_frontend = var.private_frontend_ip_configuration != null

  public_frontend_ip_config_name = local.has_public_frontend ? (
    var.public_frontend_ip_configuration.explicit_name != null
    ? var.public_frontend_ip_configuration.explicit_name
    : "${var.name_prefix}-feip"
  ) : null

  private_frontend_ip_config_name = local.has_private_frontend ? (
    var.private_frontend_ip_configuration.explicit_name != null
    ? var.private_frontend_ip_configuration.explicit_name
    : "${var.name_prefix}-privatefeip"
  ) : null

  # Active listener resolution:
  #   - public-only: always public (is_active_http_listener is only meaningful in dual-stack)
  #   - private-only: always private
  #   - dual: honor public.is_active_http_listener (precondition guarantees XOR)
  active_frontend_ip_configuration_name = (
    local.has_private_frontend && (
      !local.has_public_frontend || !var.public_frontend_ip_configuration.is_active_http_listener
    )
  ) ? local.private_frontend_ip_config_name : local.public_frontend_ip_config_name

  # WAF Custom Rule Priority Calculation
  # Lower numbers = higher priority (evaluated first).
  # Block rules must be evaluated before Allow rules to prevent bypasses.
  #
  # Priority layout:
  #   1                = allowed_https_challenges
  #   2                = allowed_monitoring_agents
  #   3                = allowed_regions (geomatch, skipped if empty)
  #   3+R..N           = allowed_ips_sensitive_paths (R = allowed_regions count 0|1)
  #   N+1              = allowed_ips
  #   N+2              = blocked_headers (single rule with multiple match_variables)
  #   N+3              = exempted_uris
  #   N+4              = allowed_hosts

  _allowed_regions_count             = var.waf_custom_rules_allowed_regions != null ? 1 : 0
  _allowed_ips_sensitive_paths_count = length(var.waf_custom_rules_allowed_ips_sensitive_paths)
  _blocked_headers_count             = length(var.waf_custom_rules_blocked_headers) > 0 ? 1 : 0

  waf_priority_allowed_https_challenges          = 1
  waf_priority_allowed_monitoring_agents         = 2
  waf_priority_allowed_regions                   = 3
  waf_priority_allowed_ips_sensitive_paths_start = 3 + local._allowed_regions_count
  waf_priority_allowed_ips                       = 3 + local._allowed_regions_count + local._allowed_ips_sensitive_paths_count
  waf_priority_blocked_headers                   = 3 + local._allowed_regions_count + local._allowed_ips_sensitive_paths_count + 1
  waf_priority_exempted_uris                     = 3 + local._allowed_regions_count + local._allowed_ips_sensitive_paths_count + 1 + local._blocked_headers_count
  waf_priority_allowed_hosts                     = 3 + local._allowed_regions_count + local._allowed_ips_sensitive_paths_count + 1 + local._blocked_headers_count + 1
}

resource "azurerm_web_application_firewall_policy" "wafpolicy" {
  count               = local.waf_enabled ? 1 : 0
  name                = var.waf_policy_settings.explicit_name != null ? var.waf_policy_settings.explicit_name : "${var.name_prefix}-wafpolicy"
  resource_group_name = var.resource_group.name
  location            = var.resource_group.location

  policy_settings {
    enabled = true
    mode    = try(var.waf_policy_settings.mode, "Prevention")

    file_upload_enforcement     = try(var.waf_policy_settings.file_upload_enforcement, true)
    file_upload_limit_in_mb     = try(var.waf_policy_settings.file_upload_limit_in_mb, 512)
    request_body_check          = try(var.waf_policy_settings.request_body_check, true)
    max_request_body_size_in_kb = try(var.waf_policy_settings.max_request_body_size_in_kb, 2000)
    request_body_enforcement    = try(var.waf_policy_settings.request_body_enforcement, true)
  }

  # Allow Let's Encrypt HTTP-01 challenges
  dynamic "custom_rules" {
    for_each = var.waf_custom_rules_allowed_https_challenges ? [1] : []
    content {
      name      = "AllowHttpsChallenges"
      priority  = local.waf_priority_allowed_https_challenges
      rule_type = "MatchRule"
      action    = "Allow"

      match_conditions {
        match_variables {
          variable_name = "RequestHeaders"
          selector      = "User-Agent"
        }
        operator           = "Contains"
        negation_condition = false
        match_values       = ["https://www.letsencrypt.org"]
        transforms         = ["Lowercase"]
      }

      match_conditions {
        match_variables {
          variable_name = "RequestUri"
        }
        operator           = "BeginsWith"
        negation_condition = false
        match_values       = ["/.well-known/acme-challenge/"]
        transforms         = ["Lowercase"]
      }
    }
  }

  # Allow Monitoring Agents to probe services
  dynamic "custom_rules" {
    for_each = var.waf_custom_rules_allowed_monitoring_agents != null ? [1] : []
    content {
      name      = "AllowMonitoringAgentsToProbeServices"
      priority  = local.waf_priority_allowed_monitoring_agents
      rule_type = "MatchRule"
      action    = "Allow"

      match_conditions {
        match_variables {
          variable_name = "RequestHeaders"
          selector      = "User-Agent"
        }
        operator           = "Equal"
        negation_condition = false
        match_values       = [var.waf_custom_rules_allowed_monitoring_agents.request_header_user_agent]
      }

      match_conditions {
        match_variables {
          variable_name = "RequestUri"
        }
        operator           = "Equal"
        negation_condition = false
        match_values       = toset(var.waf_custom_rules_allowed_monitoring_agents.probe_path_equals)
        transforms         = ["Lowercase"]
      }
    }
  }

  # Block traffic not originating from allowed regions (geomatch filtering).
  # Uses negated GeoMatch: blocks requests NOT from the specified country/region codes.
  # Reference: https://learn.microsoft.com/en-us/azure/web-application-firewall/ag/geomatch-custom-rules
  dynamic "custom_rules" {
    for_each = var.waf_custom_rules_allowed_regions != null ? [1] : []
    content {
      name      = "BlockNonAllowedRegions"
      priority  = local.waf_priority_allowed_regions
      rule_type = "MatchRule"
      action    = "Block"

      match_conditions {
        match_variables {
          variable_name = "RemoteAddr"
        }
        operator           = "GeoMatch"
        negation_condition = true
        match_values       = distinct(concat(var.waf_custom_rules_allowed_regions.region_codes, var.waf_custom_rules_allowed_regions.unknown_included ? ["ZZ"] : []))
      }
    }
  }

  # Restrict certain routes to certain IP addresses
  dynamic "custom_rules" {
    for_each = var.waf_custom_rules_allowed_ips_sensitive_paths
    content {
      name      = "RestrictAccessTo${replace(title(custom_rules.key), "-", "")}"
      priority  = local.waf_priority_allowed_ips_sensitive_paths_start + index(keys(var.waf_custom_rules_allowed_ips_sensitive_paths), custom_rules.key)
      rule_type = "MatchRule"
      action    = "Block"

      # Only create IP match condition if there are IPs to allow
      dynamic "match_conditions" {
        for_each = length(custom_rules.value.ip_allow_list) > 0 ? [1] : []
        content {
          match_variables {
            variable_name = "RemoteAddr"
          }
          operator           = "IPMatch"
          negation_condition = true
          match_values       = custom_rules.value.ip_allow_list
        }
      }

      match_conditions {
        match_variables {
          variable_name = "RequestUri"
        }
        operator           = "BeginsWith"
        negation_condition = false
        match_values       = custom_rules.value.path_begin_withs
        transforms         = ["Lowercase"]
      }
    }
  }

  # Only allow listed IP addresses and ranges for the rest
  dynamic "custom_rules" {
    for_each = length(var.waf_custom_rules_allowed_ips) > 0 ? [1] : []
    content {
      name      = "BlockUnwantedIPs"
      priority  = local.waf_priority_allowed_ips
      rule_type = "MatchRule"
      action    = "Block" # condition is negated, we block everything that does _not_ IPMatch

      match_conditions {
        match_variables {
          variable_name = "RemoteAddr"
        }
        operator           = "IPMatch"
        negation_condition = true
        match_values       = compact(var.waf_custom_rules_allowed_ips)
      }
    }
  }

  # Block requests containing specified headers to prevent header-based probing/misrouting.
  # This rule must be evaluated BEFORE exempted URIs to prevent bypass via Allow rule short-circuiting.
  dynamic "custom_rules" {
    for_each = length(var.waf_custom_rules_blocked_headers) > 0 ? [1] : []
    content {
      name      = "BlockSpecifiedHeaders"
      priority  = local.waf_priority_blocked_headers
      rule_type = "MatchRule"
      action    = "Block"

      match_conditions {
        dynamic "match_variables" {
          for_each = var.waf_custom_rules_blocked_headers
          content {
            variable_name = "RequestHeaders"
            selector      = lower(match_variables.value)
          }
        }
        operator           = "Any"
        negation_condition = false
      }
    }
  }

  # Allow certain URLs to be directly accessed without further checks (circumventing body enforcement until Unique AI properly handles multi-part uploads).
  # This Allow rule is evaluated AFTER block rules (blocked headers, IP restrictions) to prevent security bypasses.
  dynamic "custom_rules" {
    for_each = length(var.waf_custom_rules_exempted_uris) > 0 ? [1] : []
    content {
      name      = "FurtherCheckingExemptedURIs"
      priority  = local.waf_priority_exempted_uris
      rule_type = "MatchRule"
      action    = "Allow"

      match_conditions {
        match_variables {
          variable_name = "RequestUri"
        }
        operator     = "BeginsWith"
        match_values = var.waf_custom_rules_exempted_uris
        transforms   = ["Lowercase"]
      }
    }
  }

  # Allow certain host headers to pass
  dynamic "custom_rules" {
    for_each = var.waf_custom_rules_allowed_hosts != null ? [1] : []
    content {
      name      = "AllowSpecificHosts"
      priority  = local.waf_priority_allowed_hosts
      rule_type = "MatchRule"
      action    = "Allow"

      match_conditions {
        match_variables {
          variable_name = "RequestHeaders"
          selector      = var.waf_custom_rules_allowed_hosts.request_header_host
        }
        operator           = "Contains"
        negation_condition = false
        match_values       = var.waf_custom_rules_allowed_hosts.host_contains
      }
    }
  }

  # (#)
  managed_rules {
    managed_rule_set {
      type    = "OWASP"
      version = "3.2"

      dynamic "rule_group_override" {
        for_each = var.waf_managed_rules.owasp_rules
        content {
          rule_group_name = rule_group_override.value.rule_group_name
          dynamic "rule" {
            for_each = rule_group_override.value.rules
            content {
              id      = rule.value.id
              action  = rule.value.action
              enabled = rule.value.enabled
            }
          }
        }
      }
    }
    managed_rule_set {
      type    = "Microsoft_BotManagerRuleSet"
      version = "1.0"

      dynamic "rule_group_override" {
        for_each = var.waf_managed_rules.bot_rules
        content {
          rule_group_name = rule_group_override.value.rule_group_name
          dynamic "rule" {
            for_each = rule_group_override.value.rules
            content {
              id      = rule.value.id
              action  = rule.value.action
              enabled = rule.value.enabled
            }
          }
        }
      }
    }

    dynamic "exclusion" {
      for_each = var.waf_managed_rules.exclusions
      content {
        match_variable          = exclusion.value.match_variable
        selector_match_operator = exclusion.value.selector_match_operator
        selector                = exclusion.value.selector

        excluded_rule_set {
          type    = exclusion.value.excluded_rule_set.type
          version = exclusion.value.excluded_rule_set.version
          rule_group {
            rule_group_name = exclusion.value.excluded_rule_set.rule_group_name
            excluded_rules  = exclusion.value.excluded_rule_set.excluded_rules
          }
        }
      }
    }
  }
  lifecycle {
    create_before_destroy = true
  }
}


resource "azurerm_application_gateway" "appgw" {
  firewall_policy_id  = local.waf_enabled ? azurerm_web_application_firewall_policy.wafpolicy[0].id : null
  http2_enabled       = true
  location            = var.resource_group.location
  name                = var.explicit_name != null ? var.explicit_name : "${var.name_prefix}-appgw"
  resource_group_name = var.resource_group.name
  tags                = merge(var.tags, var.application_gateway_tags)
  zones               = var.zones

  # GLOBAL CONFIGURATION - Applied to all traffic
  # Controls how the Application Gateway handles request/response buffering
  global {
    request_buffering_enabled  = var.global_request_buffering_enabled
    response_buffering_enabled = var.global_response_buffering_enabled
  }

  # SKU CONFIGURATION - Defines the tier and capabilities
  # Determines performance, features, and pricing tier
  sku {
    name = var.sku.name
    tier = var.sku.tier
  }

  # AUTOSCALE CONFIGURATION - Performance scaling
  # Automatically scales the Application Gateway based on traffic load
  autoscale_configuration {
    min_capacity = var.autoscale_configuration.min_capacity
    max_capacity = var.autoscale_configuration.max_capacity
  }

  # SSL POLICY - Security configuration
  # Defines SSL/TLS security policies for HTTPS traffic
  ssl_policy {
    policy_name          = var.ssl_policy.type == "Predefined" ? var.ssl_policy.name : null
    policy_type          = var.ssl_policy.type
    min_protocol_version = var.ssl_policy.type == "Predefined" ? null : var.ssl_policy.min_protocol_version
    cipher_suites        = var.ssl_policy.type == "Predefined" ? null : var.ssl_policy.cipher_suites
  }

  # GATEWAY IP CONFIGURATION - Network connectivity
  # Defines which subnet the Application Gateway will be deployed in and under which name.
  gateway_ip_configuration {
    name      = var.gateway_ip_configuration.explicit_name != null ? var.gateway_ip_configuration.explicit_name : "${var.name_prefix}-gwip"
    subnet_id = var.gateway_ip_configuration.subnet_resource_id
  }

  # FRONTEND PORT - Port where traffic is received
  # Defines the port (80) that the Application Gateway listens on for incoming traffic
  frontend_port {
    name = var.frontend_port.explicit_name != null ? var.frontend_port.explicit_name : "${var.name_prefix}-feport"
    port = var.frontend_port.port != null ? var.frontend_port.port : 80
  }

  # PUBLIC FRONTEND IP CONFIGURATION - Internet-facing endpoint
  # Associates the Application Gateway with a public IP address for internet access.
  # Omitted when var.public_frontend_ip_configuration is null (private-only deployment).
  dynamic "frontend_ip_configuration" {
    for_each = local.has_public_frontend ? [var.public_frontend_ip_configuration] : []
    content {
      name                 = local.public_frontend_ip_config_name
      public_ip_address_id = frontend_ip_configuration.value.ip_address_resource_id
    }
  }

  # PRIVATE FRONTEND IP CONFIGURATION - Internal endpoint
  # Provides internal access to the Application Gateway within the VNet.
  # For Dynamic allocation, private_ip_address must be null (Azure assigns from subnet).
  dynamic "frontend_ip_configuration" {
    for_each = local.has_private_frontend ? [var.private_frontend_ip_configuration] : []
    content {
      name                          = local.private_frontend_ip_config_name
      subnet_id                     = frontend_ip_configuration.value.subnet_resource_id
      private_ip_address_allocation = frontend_ip_configuration.value.address_allocation
      private_ip_address = (
        frontend_ip_configuration.value.address_allocation == "Static"
        ? frontend_ip_configuration.value.private_ip_address
        : null
      )
    }
  }

  # TRUSTED ROOT CERTIFICATES - Private CA certificates
  # Uploads private CA root certificates for validating backend HTTPS connections
  dynamic "trusted_root_certificate" {
    for_each = var.trusted_root_certificates
    content {
      name = trusted_root_certificate.value.name
      data = filebase64(trusted_root_certificate.value.certificate_path)
    }
  }

  # BACKEND ADDRESS POOL - Destination servers
  # Defines the backend servers/services that will receive the traffic
  # 🔧 Fully controlled by AGIC, only here to satisfy initial terraform
  backend_address_pool {
    name = "${var.name_prefix}-beap"
  }

  # BACKEND HTTP SETTINGS - How to communicate with backend
  # Defines protocol, port, timeout, and session affinity settings for backend communication
  # 🔧 Fully controlled by AGIC, only here to satisfy initial terraform
  backend_http_settings {
    name                  = "${var.name_prefix}-be-htst"
    cookie_based_affinity = "Disabled"
    port                  = 80
    protocol              = "Http"
  }

  # HTTP LISTENER - Traffic reception point
  # Listens for incoming HTTP traffic on the specified frontend IP and port
  # Routes traffic based on whether private or public frontend is enabled
  # 🔧 Fully controlled by AGIC, only here to satisfy initial terraform
  http_listener {
    name                           = "${var.name_prefix}-httplstn"
    frontend_ip_configuration_name = local.active_frontend_ip_configuration_name
    frontend_port_name             = "${var.name_prefix}-feport"
    protocol                       = "Http"
  }

  # REQUEST ROUTING RULE - Traffic routing logic
  # Defines how incoming requests are routed from the listener to the backend
  # 🔧 Fully controlled by AGIC, only here to satisfy initial terraform
  request_routing_rule {
    backend_address_pool_name  = "${var.name_prefix}-beap"
    backend_http_settings_name = "${var.name_prefix}-be-htst"
    http_listener_name         = "${var.name_prefix}-httplstn"
    name                       = "${var.name_prefix}-rqrt"
    priority                   = 100
    rule_type                  = "Basic"
  }

  # REWRITE RULE SET - Rewrites requests and responses in flight
  # Modifies response headers to add security headers and remove sensitive information
  rewrite_rule_set {
    name = "security-headers"

    # Adds HSTS header for security
    rewrite_rule {
      name          = "set-hsts-header"
      rule_sequence = 100

      response_header_configuration {
        header_name  = "Strict-Transport-Security"
        header_value = "max-age=31536000; includeSubDomains"
      }
    }
    # Adds X-Content-Type-Options header
    rewrite_rule {
      name          = "set-nosniff-header"
      rule_sequence = 101

      response_header_configuration {
        header_name  = "X-Content-Type-Options"
        header_value = "nosniff"
      }
    }
    # Adds XSS protection header
    rewrite_rule {
      name          = "set-xss-header"
      rule_sequence = 102

      response_header_configuration {
        header_name  = "X-XSS-Protection"
        header_value = "1; mode=block"
      }
    }
    # Adds referrer policy header
    rewrite_rule {
      name          = "set-ref-header"
      rule_sequence = 103

      response_header_configuration {
        header_name  = "Referrer-Policy"
        header_value = "same-origin"
      }
    }
    # Removes server header for security
    rewrite_rule {
      name          = "delete-server-header"
      rule_sequence = 104

      response_header_configuration {
        header_name  = "Server"
        header_value = ""
      }
    }
  }

  # LIFECYCLE CONFIGURATION - Terraform state management
  # Prevents Terraform from managing certain settings that are controlled by external systems
  # (like Kubernetes Ingress Controller).
  #
  # Note: `frontend_ip_configuration` is intentionally NOT in ignore_changes — the module
  # must re-assert the desired frontend shape (public, private, or dual). AGIC does not
  # manage these blocks today; if that ever changes upstream, revisit.
  #
  # Preconditions live here (not as variable validations) because they reference multiple
  # variables. Variable-level `validation` blocks cannot reference other variables on
  # Terraform < 1.9, and the module pins `>= 1.5` in provider.tf.
  lifecycle {
    precondition {
      condition     = var.public_frontend_ip_configuration != null || var.private_frontend_ip_configuration != null
      error_message = "At least one of public_frontend_ip_configuration or private_frontend_ip_configuration must be set."
    }

    precondition {
      # Private-only mode (public null + private set) requires a v2 SKU per Azure platform.
      condition = (
        var.public_frontend_ip_configuration != null
        || var.private_frontend_ip_configuration == null
        || contains(["Standard_v2", "WAF_v2"], var.sku.tier)
      )
      error_message = "Private-only Application Gateway requires Standard_v2 or WAF_v2 SKU."
    }

    precondition {
      # Static allocation requires an IP literal; Dynamic must NOT have one.
      condition = (
        var.private_frontend_ip_configuration == null
        || (var.private_frontend_ip_configuration.address_allocation == "Static"
        && var.private_frontend_ip_configuration.private_ip_address != null)
        || (var.private_frontend_ip_configuration.address_allocation == "Dynamic"
        && var.private_frontend_ip_configuration.private_ip_address == null)
      )
      error_message = "private_frontend_ip_configuration: Static allocation requires private_ip_address; Dynamic allocation must omit it."
    }

    precondition {
      # In dual-stack mode, exactly one frontend must claim the bootstrap http_listener.
      condition = (
        var.public_frontend_ip_configuration == null
        || var.private_frontend_ip_configuration == null
        || var.public_frontend_ip_configuration.is_active_http_listener != var.private_frontend_ip_configuration.is_active_http_listener
      )
      error_message = "In dual-stack mode, exactly one of public/private is_active_http_listener must be true (XOR)."
    }

    ignore_changes = [
      # these settings are all ignored as they are controlled by the Application Gateway Ingress Controller
      backend_http_settings,
      backend_address_pool,
      probe,
      frontend_port,
      http_listener,
      redirect_configuration,
      request_routing_rule,
      ssl_certificate,
      url_path_map,
      tags["ingress-for-aks-cluster-id"],
      tags["managed-by-k8s-ingress"]
    ]
  }
}

resource "azurerm_monitor_diagnostic_setting" "agw_diagnostic" {
  count = var.monitor_diagnostic_setting != null ? 1 : 0

  name                           = var.monitor_diagnostic_setting != null ? (var.monitor_diagnostic_setting.explicit_name != null ? var.monitor_diagnostic_setting.explicit_name : "log-${var.name_prefix}-appgw") : "log-${var.name_prefix}-appgw"
  target_resource_id             = azurerm_application_gateway.appgw.id
  log_analytics_destination_type = var.monitor_diagnostic_setting.log_analytics_destination_type
  log_analytics_workspace_id     = var.monitor_diagnostic_setting.log_analytics_workspace_id

  dynamic "enabled_log" {
    for_each = var.monitor_diagnostic_setting.enabled_log != null ? var.monitor_diagnostic_setting.enabled_log : []
    content {
      category_group = enabled_log.value.category_group
    }
  }
}
