locals {
  maintenance_window_validations = {
    valid_frequencies  = ["Daily", "Weekly", "AbsoluteMonthly", "RelativeMonthly"]
    valid_days_of_week = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    valid_week_indexes = ["First", "Second", "Third", "Fourth", "Last"]
    time_format_regex  = "^([01]?[0-9]|2[0-3]):[0-5][0-9]$"
    utc_offset_regex   = "^[+-]([01]?[0-9]|2[0-3]):[0-5][0-9]$"
  }

  # Pools whose LocalDNS profile the module sets through the Azure API, keyed by pool name.
  local_dns_pools = merge(
    var.default_node_pool.local_dns_mode != null ? { default = var.default_node_pool.local_dns_mode } : {},
    { for k, v in var.node_pool_settings : k => v.local_dns_mode if v.local_dns_mode != null },
    { for k, v in var.spot_node_pool_settings : k => v.local_dns_mode if v.local_dns_mode != null },
    { for k, v in var.kata_node_pool_settings : k => v.local_dns_mode if v.local_dns_mode != null },
  )

  advanced_networking_security = try(var.network_profile.advanced_networking_security, null)
}

resource "azurerm_kubernetes_cluster" "cluster" {
  name                                = var.cluster_name
  location                            = var.resource_group_location
  resource_group_name                 = var.resource_group_name
  dns_prefix                          = var.cluster_name
  kubernetes_version                  = var.kubernetes_version
  node_resource_group                 = var.node_rg_name
  tags                                = var.tags
  azure_policy_enabled                = var.azure_policy_enabled
  local_account_disabled              = var.local_account_disabled
  oidc_issuer_enabled                 = var.oidc_issuer_enabled
  workload_identity_enabled           = var.workload_identity_enabled
  private_cluster_enabled             = var.private_cluster_enabled
  cost_analysis_enabled               = var.cost_analysis_enabled
  private_cluster_public_fqdn_enabled = var.private_cluster_public_fqdn_enabled
  sku_tier                            = var.sku_tier
  private_dns_zone_id                 = var.private_dns_zone_id
  automatic_upgrade_channel           = var.automatic_upgrade_channel
  node_os_upgrade_channel             = var.node_os_upgrade_channel
  disk_encryption_set_id              = var.disk_encryption_set_id

  dynamic "upgrade_override" {
    for_each = var.upgrade_override != null ? [1] : []
    content {
      force_upgrade_enabled = var.upgrade_override.force_upgrade_enabled
      effective_until       = var.upgrade_override.effective_until
    }
  }

  dynamic "network_profile" {
    for_each = var.network_profile != null ? [1] : []
    content {
      network_data_plane  = var.network_profile.network_data_plane
      network_plugin      = var.network_profile.network_plugin
      network_plugin_mode = var.network_profile.network_plugin_mode
      network_policy      = var.network_profile.network_policy
      pod_cidr            = var.network_profile.pod_cidr
      service_cidr        = var.network_profile.service_cidr
      dns_service_ip      = var.network_profile.dns_service_ip
      outbound_type       = var.network_profile.outbound_type
      dynamic "load_balancer_profile" {
        for_each = var.network_profile.outbound_type == "loadBalancer" ? [1] : []
        content {
          idle_timeout_in_minutes   = var.network_profile.idle_timeout_in_minutes
          managed_outbound_ip_count = var.network_profile.managed_outbound_ip_count
          outbound_ip_address_ids   = var.network_profile.outbound_ip_address_ids
          outbound_ip_prefix_ids    = var.network_profile.outbound_ip_prefix_ids
          outbound_ports_allocated  = var.network_profile.outbound_ports_allocated
        }
      }
      dynamic "advanced_networking" {
        for_each = var.network_profile.advanced_networking_enabled ? [1] : []
        content {
          observability_enabled = true
          security_enabled      = true
        }
      }
    }
  }

  dynamic "api_server_access_profile" {
    for_each = var.api_server_authorized_ip_ranges != null ? [1] : []
    content {
      authorized_ip_ranges = var.api_server_authorized_ip_ranges
    }
  }

  storage_profile {
    blob_driver_enabled = true
  }

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled     = true
    admin_group_object_ids = var.admin_group_object_ids
    tenant_id              = var.tenant_id
  }

  workload_autoscaler_profile {
    keda_enabled                    = true
    vertical_pod_autoscaler_enabled = false
  }

  maintenance_window {
    allowed {
      day   = var.maintenance_window_day
      hours = range(var.maintenance_window_start, var.maintenance_window_end)
    }
  }

  dynamic "maintenance_window_auto_upgrade" {
    for_each = var.maintenance_window_auto_upgrade != null ? [1] : []
    content {
      frequency    = var.maintenance_window_auto_upgrade.frequency
      interval     = var.maintenance_window_auto_upgrade.interval
      duration     = var.maintenance_window_auto_upgrade.duration
      day_of_week  = var.maintenance_window_auto_upgrade.day_of_week
      day_of_month = var.maintenance_window_auto_upgrade.day_of_month
      week_index   = var.maintenance_window_auto_upgrade.week_index
      start_time   = var.maintenance_window_auto_upgrade.start_time
      utc_offset   = var.maintenance_window_auto_upgrade.utc_offset
      start_date   = var.maintenance_window_auto_upgrade.start_date
      dynamic "not_allowed" {
        for_each = var.maintenance_window_auto_upgrade.not_allowed
        content {
          start = not_allowed.value.start
          end   = not_allowed.value.end
        }
      }
    }
  }

  dynamic "maintenance_window_node_os" {
    for_each = var.maintenance_window_node_os != null ? [1] : []
    content {
      frequency    = var.maintenance_window_node_os.frequency
      interval     = var.maintenance_window_node_os.interval
      duration     = var.maintenance_window_node_os.duration
      day_of_week  = var.maintenance_window_node_os.day_of_week
      day_of_month = var.maintenance_window_node_os.day_of_month
      week_index   = var.maintenance_window_node_os.week_index
      start_time   = var.maintenance_window_node_os.start_time
      utc_offset   = var.maintenance_window_node_os.utc_offset
      start_date   = var.maintenance_window_node_os.start_date
      dynamic "not_allowed" {
        for_each = var.maintenance_window_node_os.not_allowed
        content {
          start = not_allowed.value.start
          end   = not_allowed.value.end
        }
      }
    }
  }

  dynamic "auto_scaler_profile" {
    for_each = var.node_autoscaling.mode == "cluster-autoscaler" ? [1] : []
    content {
      max_graceful_termination_sec     = var.node_autoscaling.profile.max_graceful_termination_sec
      skip_nodes_with_local_storage    = var.node_autoscaling.profile.skip_nodes_with_local_storage
      expander                         = var.node_autoscaling.profile.expander
      scale_down_unneeded              = var.node_autoscaling.profile.scale_down_unneeded
      scale_down_delay_after_delete    = var.node_autoscaling.profile.scale_down_delay_after_delete
      scale_down_utilization_threshold = var.node_autoscaling.profile.scale_down_utilization_threshold
    }
  }

  node_provisioning_profile {
    mode               = var.node_autoscaling.mode == "node-auto-provisioning" ? "Auto" : "Manual"
    default_node_pools = var.node_autoscaling.mode == "node-auto-provisioning" ? var.node_autoscaling.node_auto_provisioning.default_node_pools : null
  }

  default_node_pool {
    name                         = "default"
    temporary_name_for_rotation  = var.default_node_pool.temporary_name_for_rotation
    vm_size                      = var.default_node_pool.vm_size
    auto_scaling_enabled         = var.node_autoscaling.mode == "cluster-autoscaler"
    min_count                    = var.node_autoscaling.mode == "cluster-autoscaler" ? var.default_node_pool.min_count : null
    max_count                    = var.node_autoscaling.mode == "cluster-autoscaler" ? var.default_node_pool.max_count : null
    node_count                   = var.node_autoscaling.mode == "cluster-autoscaler" ? null : var.default_node_pool.node_count
    max_pods                     = var.default_node_pool.max_pods
    os_disk_size_gb              = var.default_node_pool.os_disk_size_gb
    os_disk_type                 = var.default_node_pool.os_disk_type
    os_sku                       = var.default_node_pool.os_sku
    host_encryption_enabled      = var.default_node_pool.host_encryption_enabled
    type                         = "VirtualMachineScaleSets"
    vnet_subnet_id               = var.default_subnet_nodes_id
    pod_subnet_id                = var.segregated_node_and_pod_subnets_enabled ? coalesce(var.default_subnet_pods_id, var.default_subnet_nodes_id) : null
    zones                        = var.default_node_pool.zones
    tags                         = var.tags
    only_critical_addons_enabled = true
    upgrade_settings {
      max_surge                     = var.max_surge
      drain_timeout_in_minutes      = var.drain_timeout_in_minutes
      node_soak_duration_in_minutes = var.node_soak_duration_in_minutes
      undrainable_node_behavior     = var.undrainable_node_behavior
    }
  }

  identity {
    type         = var.control_plane_identity.type
    identity_ids = var.control_plane_identity.type == "UserAssigned" ? var.control_plane_identity.identity_ids : null
  }

  dynamic "kubelet_identity" {
    for_each = var.kubelet_identity != null ? [var.kubelet_identity] : []
    content {
      client_id                 = kubelet_identity.value.client_id
      object_id                 = kubelet_identity.value.object_id
      user_assigned_identity_id = kubelet_identity.value.user_assigned_identity_id
    }
  }

  dynamic "oms_agent" {
    for_each = var.log_analytics_workspace != null && var.data_plane_logs.enabled ? [1] : []
    content {
      log_analytics_workspace_id      = var.log_analytics_workspace.id
      msi_auth_for_monitoring_enabled = true
    }
  }

  dynamic "microsoft_defender" {
    for_each = var.defender_log_analytics_workspace_id != null ? [1] : []
    content {
      log_analytics_workspace_id = var.defender_log_analytics_workspace_id
    }
  }

  key_vault_secrets_provider {
    secret_rotation_enabled = true
  }

  dynamic "ingress_application_gateway" {
    for_each = var.application_gateway_id != null ? [1] : []
    content {
      gateway_id = var.application_gateway_id
    }
  }

  dynamic "monitor_metrics" {
    for_each = var.azure_prometheus_grafana_monitor.enabled ? [1] : []
    content {
      annotations_allowed = true
      labels_allowed      = true
    }
  }

  timeouts {
    update = "30m"
  }

  lifecycle {
    ignore_changes = [kubernetes_version]
  }
}

resource "azurerm_kubernetes_cluster_node_pool" "node_pool" {
  for_each              = var.node_pool_settings
  kubernetes_cluster_id = azurerm_kubernetes_cluster.cluster.id

  auto_scaling_enabled        = each.value.auto_scaling_enabled
  host_encryption_enabled     = each.value.host_encryption_enabled
  max_count                   = each.value.max_count
  max_pods                    = try(each.value.max_pods, null)
  min_count                   = each.value.min_count
  node_count                  = each.value.node_count
  mode                        = each.value.mode
  name                        = each.key
  node_labels                 = each.value.node_labels
  node_taints                 = each.value.node_taints
  os_disk_size_gb             = each.value.os_disk_size_gb
  os_disk_type                = each.value.os_disk_type
  os_sku                      = each.value.os_sku
  os_type                     = each.value.os_type
  pod_subnet_id               = var.segregated_node_and_pod_subnets_enabled ? coalesce(each.value.subnet_pods_id, each.value.subnet_nodes_id, var.default_subnet_pods_id, var.default_subnet_nodes_id) : null
  tags                        = var.tags
  temporary_name_for_rotation = coalesce(each.value.temporary_name_for_rotation, "${each.key}repl")
  vm_size                     = each.value.vm_size
  vnet_subnet_id              = coalesce(each.value.subnet_nodes_id, var.default_subnet_nodes_id)
  zones                       = each.value.zones

  upgrade_settings {
    max_surge                     = each.value.upgrade_settings.max_surge
    drain_timeout_in_minutes      = each.value.upgrade_settings.drain_timeout_in_minutes
    node_soak_duration_in_minutes = each.value.upgrade_settings.node_soak_duration_in_minutes
    undrainable_node_behavior     = each.value.upgrade_settings.undrainable_node_behavior
  }
}

resource "azurerm_kubernetes_cluster_node_pool" "spot_node_pool" {
  for_each              = var.spot_node_pool_settings
  kubernetes_cluster_id = azurerm_kubernetes_cluster.cluster.id

  auto_scaling_enabled        = each.value.auto_scaling_enabled
  host_encryption_enabled     = each.value.host_encryption_enabled
  eviction_policy             = each.value.eviction_policy
  max_count                   = each.value.max_count
  max_pods                    = try(each.value.max_pods, null)
  min_count                   = each.value.min_count
  mode                        = each.value.mode
  name                        = each.key
  node_labels                 = merge(each.value.node_labels, { "kubernetes.azure.com/scalesetpriority" = "spot" })
  node_taints                 = distinct(concat(["kubernetes.azure.com/scalesetpriority=spot:NoSchedule"], each.value.node_taints))
  os_disk_size_gb             = each.value.os_disk_size_gb
  os_disk_type                = each.value.os_disk_type
  os_sku                      = each.value.os_sku
  os_type                     = each.value.os_type
  pod_subnet_id               = var.segregated_node_and_pod_subnets_enabled ? coalesce(each.value.subnet_pods_id, each.value.subnet_nodes_id, var.default_subnet_pods_id, var.default_subnet_nodes_id) : null
  priority                    = "Spot"
  spot_max_price              = each.value.spot_max_price
  tags                        = var.tags
  temporary_name_for_rotation = coalesce(each.value.temporary_name_for_rotation, "${each.key}repl")
  vm_size                     = each.value.vm_size
  vnet_subnet_id              = coalesce(each.value.subnet_nodes_id, var.default_subnet_nodes_id)
  zones                       = each.value.zones

  upgrade_settings {
    max_surge                     = each.value.upgrade_settings.max_surge
    drain_timeout_in_minutes      = each.value.upgrade_settings.drain_timeout_in_minutes
    node_soak_duration_in_minutes = each.value.upgrade_settings.node_soak_duration_in_minutes
    undrainable_node_behavior     = each.value.upgrade_settings.undrainable_node_behavior
  }
}

resource "azurerm_kubernetes_cluster_node_pool" "kata_node_pool" {
  for_each              = var.kata_node_pool_settings
  kubernetes_cluster_id = azurerm_kubernetes_cluster.cluster.id

  auto_scaling_enabled        = each.value.auto_scaling_enabled
  host_encryption_enabled     = each.value.host_encryption_enabled
  max_count                   = each.value.max_count
  max_pods                    = try(each.value.max_pods, null)
  min_count                   = each.value.min_count
  node_count                  = each.value.node_count
  mode                        = each.value.mode
  name                        = each.key
  node_labels                 = merge(each.value.node_labels, { "workload-runtime" = "kata" })
  node_taints                 = distinct(concat(["workload-runtime=kata:NoSchedule"], each.value.node_taints))
  os_disk_size_gb             = each.value.os_disk_size_gb
  os_disk_type                = each.value.os_disk_type
  os_sku                      = each.value.os_sku
  os_type                     = each.value.os_type
  pod_subnet_id               = var.segregated_node_and_pod_subnets_enabled ? coalesce(each.value.subnet_pods_id, each.value.subnet_nodes_id, var.default_subnet_pods_id, var.default_subnet_nodes_id) : null
  tags                        = var.tags
  temporary_name_for_rotation = coalesce(each.value.temporary_name_for_rotation, "${each.key}repl")
  vm_size                     = each.value.vm_size
  vnet_subnet_id              = coalesce(each.value.subnet_nodes_id, var.default_subnet_nodes_id)
  workload_runtime            = "KataVmIsolation"
  zones                       = each.value.zones

  upgrade_settings {
    max_surge                     = each.value.upgrade_settings.max_surge
    drain_timeout_in_minutes      = each.value.upgrade_settings.drain_timeout_in_minutes
    node_soak_duration_in_minutes = each.value.upgrade_settings.node_soak_duration_in_minutes
    undrainable_node_behavior     = each.value.upgrade_settings.undrainable_node_behavior
  }
}

# azurerm has no field for the LocalDNS profile of a node pool, so the module writes it through
# the Azure API once the pool exists. The update reads the pool and sends it back with the new
# profile; destroying this resource leaves the profile in Azure as it is.
resource "azapi_update_resource" "node_pool_local_dns" {
  for_each    = local.local_dns_pools
  type        = "Microsoft.ContainerService/managedClusters/agentPools@2026-01-01"
  resource_id = "${azurerm_kubernetes_cluster.cluster.id}/agentPools/${each.key}"

  body = {
    properties = {
      localDNSProfile = {
        mode = each.value
      }
    }
  }

  # AKS runs one operation per cluster at a time, so wait for the pools before changing them.
  depends_on = [
    azurerm_kubernetes_cluster_node_pool.node_pool,
    azurerm_kubernetes_cluster_node_pool.spot_node_pool,
    azurerm_kubernetes_cluster_node_pool.kata_node_pool,
  ]
}

# azurerm sets only the observability and security switches of Advanced Container Networking
# Services. The policy level and WireGuard transit encryption go through the Azure API. The
# update reads the cluster and sends it back with these fields; destroying this resource leaves
# them in Azure as they are.
resource "azapi_update_resource" "advanced_networking_security" {
  count       = local.advanced_networking_security != null ? 1 : 0
  type        = "Microsoft.ContainerService/managedClusters@2026-01-01"
  resource_id = azurerm_kubernetes_cluster.cluster.id

  body = {
    properties = {
      networkProfile = {
        advancedNetworking = {
          enabled = true
          security = {
            enabled                 = true
            advancedNetworkPolicies = local.advanced_networking_security.advanced_network_policies
            transitEncryption = {
              type = local.advanced_networking_security.transit_encryption_enabled ? "WireGuard" : "None"
            }
          }
        }
      }
    }
  }

  depends_on = [
    azurerm_kubernetes_cluster_node_pool.node_pool,
    azurerm_kubernetes_cluster_node_pool.spot_node_pool,
    azurerm_kubernetes_cluster_node_pool.kata_node_pool,
    azapi_update_resource.node_pool_local_dns,
  ]
}
