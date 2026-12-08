locals {
  diagnostic_settings_unsupported_categories = {
    for name, setting in var.diagnostic_settings : name => [
      for category in distinct(setting.log_categories) : category
      if !contains(data.azurerm_monitor_diagnostic_categories.aks[0].log_category_types, category)
    ]
  }
}

data "azurerm_monitor_diagnostic_categories" "aks" {
  count       = length(var.diagnostic_settings) > 0 ? 1 : 0
  resource_id = azurerm_kubernetes_cluster.cluster.id
}

resource "azurerm_monitor_diagnostic_setting" "this" {
  for_each = var.diagnostic_settings

  name                           = each.key
  target_resource_id             = azurerm_kubernetes_cluster.cluster.id
  log_analytics_workspace_id     = each.value.log_analytics_workspace_id
  log_analytics_destination_type = each.value.log_analytics_workspace_id != null ? each.value.log_analytics_destination_type : null
  storage_account_id             = each.value.storage_account_id
  eventhub_authorization_rule_id = each.value.eventhub_authorization_rule_id
  eventhub_name                  = each.value.eventhub_name

  dynamic "enabled_log" {
    for_each = distinct(each.value.log_categories)
    content {
      category = enabled_log.value
    }
  }

  dynamic "enabled_log" {
    for_each = distinct(each.value.log_category_groups)
    content {
      category_group = enabled_log.value
    }
  }

  dynamic "enabled_metric" {
    for_each = distinct(each.value.metrics)
    content {
      category = enabled_metric.value
    }
  }

  lifecycle {
    precondition {
      condition     = length(local.diagnostic_settings_unsupported_categories[each.key]) == 0
      error_message = "diagnostic_settings.${each.key}: unsupported log categories ${join(", ", local.diagnostic_settings_unsupported_categories[each.key])}. Supported: ${join(", ", data.azurerm_monitor_diagnostic_categories.aks[0].log_category_types)}."
    }
  }
}

# The single setting before 10.0.0. A caller that keeps the key "aks-diagnostic-logs" sees a move, not a replacement.
moved {
  from = azurerm_monitor_diagnostic_setting.aks_diagnostic_logs[0]
  to   = azurerm_monitor_diagnostic_setting.this["aks-diagnostic-logs"]
}

resource "azurerm_monitor_data_collection_rule" "ci_dcr" {
  count               = var.log_analytics_workspace != null && var.data_plane_logs.enabled ? 1 : 0
  name                = "${var.cluster_name}-ci-dcr"
  resource_group_name = var.log_analytics_workspace.resource_group_name
  location            = var.log_analytics_workspace.location
  tags                = var.tags
  kind                = "Linux"

  destinations {
    log_analytics {
      name                  = "ciworkspace"
      workspace_resource_id = var.log_analytics_workspace.id
    }
  }

  data_flow {
    streams      = var.data_plane_logs.streams
    destinations = ["ciworkspace"]
  }

  data_sources {
    extension {
      name           = "ContainerInsightsExtension"
      streams        = var.data_plane_logs.streams
      extension_name = "ContainerInsights"
      extension_json = jsonencode({
        dataCollectionSettings = {
          interval               = "10m"
          namespaceFilteringMode = "Exclude"
          namespaces = [
            "kube-system",
            "gatekeeper-system",
            "azure-arc"
          ]
          enableContainerLogV2 = true
        }
      })
    }
  }
}

resource "azurerm_monitor_data_collection_rule_association" "ci_dcr_asc" {
  count                   = var.log_analytics_workspace != null && var.data_plane_logs.enabled ? 1 : 0
  name                    = "${var.cluster_name}-ci-dcr-asc"
  target_resource_id      = azurerm_kubernetes_cluster.cluster.id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.ci_dcr[0].id
}
