locals {
  # User-assigned identities per account: the ones from `identity` plus the one that reads the customer-managed key.
  user_assigned_identity_ids = {
    for k, v in var.cognitive_accounts : k => distinct(concat(
      coalesce(try(v.identity.identity_ids, null), []),
      v.customer_managed_key != null ? [v.customer_managed_key.user_assigned_identity.resource_id] : []
    ))
  }

  accounts_with_cmk = {
    for k, v in var.cognitive_accounts : k => v
    if v.customer_managed_key != null
  }

  model_version_endpoints = [
    for account_key, account in azurerm_cognitive_account.aca : {
      "endpoint" : account.endpoint,
      "location" : account.location,
      "key" : var.cognitive_accounts[account_key].model_definitions_auth_strategy_injected == "ApiKey" ? (account.primary_access_key != null ? account.primary_access_key : local.key_placeholder) : "WORKLOAD_IDENTITY", # to be a real enum, this would need to be adjusted to support more than two values (switch instead of if/else so to say)
      "models" : [
        for deployment in azurerm_cognitive_deployment.deployments : {
          "deploymentName" : deployment.name,
          "modelName" : deployment.model[0].name,
          "modelVersion" : deployment.model[0].version,
          "${var.endpoint_definitions_secret.sku_capacity_field_name}" : deployment.sku[0].capacity,
          "${var.endpoint_definitions_secret.sku_name_field_name}" : deployment.sku[0].name
        } if deployment.cognitive_account_id == account.id
      ]
    }
  ]

  flattened_deployments = flatten([
    for account_key, account in var.cognitive_accounts : [
      for deployment in account.cognitive_deployments : {
        account_key            = account_key
        name                   = deployment.name
        model_name             = deployment.model_name
        model_version          = deployment.model_version
        model_format           = deployment.model_format
        sku_capacity           = deployment.sku_capacity
        sku_name               = deployment.sku_name
        rai_policy_name        = deployment.rai_policy_name
        version_upgrade_option = deployment.version_upgrade_option
      }
    ]
  ])
}

resource "azurerm_cognitive_account" "aca" {
  for_each = var.cognitive_accounts

  custom_subdomain_name              = each.value.custom_subdomain_name
  fqdns                              = each.value.fqdns
  kind                               = each.value.kind
  local_auth_enabled                 = each.value.local_auth_enabled
  location                           = each.value.location
  name                               = each.value.name
  outbound_network_access_restricted = each.value.outbound_network_access_restricted
  public_network_access_enabled      = each.value.public_network_access_enabled
  resource_group_name                = var.resource_group_name
  sku_name                           = each.value.sku_name
  tags                               = merge(var.tags, each.value.extra_tags)

  dynamic "identity" {
    for_each = each.value.identity != null || each.value.customer_managed_key != null ? [1] : []
    content {
      type = join(", ", compact([
        strcontains(try(each.value.identity.type, ""), "SystemAssigned") ? "SystemAssigned" : "",
        length(local.user_assigned_identity_ids[each.key]) > 0 ? "UserAssigned" : "",
      ]))
      identity_ids = length(local.user_assigned_identity_ids[each.key]) > 0 ? local.user_assigned_identity_ids[each.key] : null
    }
  }

  lifecycle {
    ignore_changes = [customer_managed_key]
  }
}

resource "azurerm_cognitive_deployment" "deployments" {

  for_each = {
    for deployment in local.flattened_deployments : "${deployment.account_key}-${deployment.name}" => deployment
  }

  cognitive_account_id   = azurerm_cognitive_account.aca[each.value.account_key].id
  name                   = each.value.name
  rai_policy_name        = each.value.rai_policy_name
  version_upgrade_option = each.value.version_upgrade_option

  model {
    format  = each.value.model_format
    name    = each.value.model_name
    version = each.value.model_version
  }

  sku {
    capacity = each.value.sku_capacity
    name     = each.value.sku_name
  }
}

resource "azurerm_private_endpoint" "pe" {
  for_each            = { for k, v in var.cognitive_accounts : k => v if try(v.private_endpoint != null, false) }
  name                = "${each.key}-pe"
  location            = each.value.private_endpoint.vnet_location != null ? each.value.private_endpoint.vnet_location : each.value.location
  resource_group_name = var.resource_group_name
  subnet_id           = each.value.private_endpoint.subnet_id

  private_service_connection {
    name                           = "${each.key}-psc"
    private_connection_resource_id = azurerm_cognitive_account.aca[each.key].id
    is_manual_connection           = false
    subresource_names              = ["account"]
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [each.value.private_endpoint.private_dns_zone_id]
  }
}

locals {
  # Compute effective diagnostic settings per account:
  # - Per-account settings take precedence
  # - Falls back to global diagnostic_settings
  # - If both are null, the account is excluded
  # https://learn.microsoft.com/en-us/azure/ai-services/openai/how-to/monitoring
  effective_diagnostic_settings = {
    for account_key, account in var.cognitive_accounts :
    account_key => coalesce(account.diagnostic_settings, var.diagnostic_settings)
    if account.diagnostic_settings != null || var.diagnostic_settings != null
  }
}

resource "azurerm_monitor_diagnostic_setting" "cognitive_account" {
  for_each = local.effective_diagnostic_settings

  name                       = "${each.key}-diagnostic-logs"
  target_resource_id         = azurerm_cognitive_account.aca[each.key].id
  log_analytics_workspace_id = each.value.log_analytics_workspace_id

  dynamic "enabled_log" {
    for_each = length(each.value.log_category_groups) > 0 ? [] : each.value.log_categories
    content {
      category = enabled_log.value
    }
  }

  dynamic "enabled_log" {
    for_each = each.value.log_category_groups
    content {
      category_group = enabled_log.value
    }
  }

  dynamic "enabled_metric" {
    for_each = each.value.metric_categories
    content {
      category = enabled_metric.value
    }
  }
}

resource "azurerm_cognitive_account_customer_managed_key" "cmk" {
  for_each = local.accounts_with_cmk

  cognitive_account_id = azurerm_cognitive_account.aca[each.key].id
  key_vault_key_id     = each.value.customer_managed_key.key_vault_key_id
  identity_client_id   = each.value.customer_managed_key.user_assigned_identity.client_id
}
