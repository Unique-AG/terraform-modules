# Plan-time checks for control_plane_identity, node_count, network_profile.pod_cidr and grafana_name.
#
# The runs plan tests/fixtures/plan, which links every module file except outputs.tf, so the
# assertions can read the module's resources and locals directly. The module itself cannot be
# planned as the root of a mocked test: kubelet_identity is a block the mock never fills, so the
# kubelet identity outputs fail, and the cluster_resource output holds sensitive values that a
# root module must not export without sensitive = true.
#
# node_count and pod_cidr are optional and computed in azurerm. The overrides below fill them
# with sentinels during plan (999 and 192.0.2.0/24) only when the module leaves them unset, so a
# sentinel in the plan means "not set by the module" and any other value came from the input.
mock_provider "azurerm" {}

override_resource {
  target          = azurerm_kubernetes_cluster.cluster
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-unique-uat01-core/providers/Microsoft.ContainerService/managedClusters/aks-unique-uat01"
    network_profile = {
      pod_cidr = "192.0.2.0/24"
    }
  }
}

override_resource {
  target          = azurerm_kubernetes_cluster_node_pool.node_pool
  override_during = plan
  values = {
    node_count = 999
  }
}

override_resource {
  target          = azurerm_kubernetes_cluster_node_pool.kata_node_pool
  override_during = plan
  values = {
    node_count = 999
  }
}

# Shape of the existing UAT caller (module pinned at 7336995): Azure CNI with Cilium, no overlay,
# NAT gateway egress, auto scaling user pools, one Kata pool and none of the new inputs.
variables {
  cluster_name              = "aks-unique-uat01"
  resource_group_name       = "rg-unique-uat01-core"
  resource_group_location   = "switzerlandnorth"
  node_rg_name              = "MC-aks-unique-uat01"
  tenant_id                 = "00000000-0000-0000-0000-000000000000"
  default_subnet_nodes_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-unique-uat01-core/providers/Microsoft.Network/virtualNetworks/vnet/subnets/aks-nodes"
  default_subnet_pods_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-unique-uat01-core/providers/Microsoft.Network/virtualNetworks/vnet/subnets/aks-pods"
  default_action_group_ids  = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-unique-uat01-core/providers/Microsoft.Insights/actionGroups/ag-default"]
  automatic_upgrade_channel = "rapid"
  kubernetes_version        = "1.31.8"

  default_node_pool = {
    vm_size         = "Standard_D4ads_v6"
    min_count       = 2
    max_count       = 5
    os_disk_size_gb = 100
    zones           = ["1", "2"]
  }

  control_plane_logs = {
    categories = ["cluster-autoscaler"]
  }

  log_analytics_workspace = {
    id                  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-unique-uat01-core/providers/Microsoft.OperationalInsights/workspaces/law"
    location            = "switzerlandnorth"
    resource_group_name = "rg-unique-uat01-core"
  }

  network_profile = {
    network_plugin              = "azure"
    network_data_plane          = "cilium"
    network_policy              = "cilium"
    advanced_networking_enabled = true
    idle_timeout_in_minutes     = 100
    outbound_type               = "userAssignedNATGateway"
  }

  node_pool_settings = {
    steady = {
      auto_scaling_enabled = true
      max_count            = 10
      min_count            = 2
      mode                 = "User"
      node_taints          = []
      os_disk_size_gb      = 100
      os_sku               = "AzureLinux"
      vm_size              = "Standard_D8ads_v6"
      zones                = ["1", "2"]
      upgrade_settings = {
        max_surge                 = 1
        drain_timeout_in_minutes  = 30
        undrainable_node_behavior = "Cordon"
      }
      node_labels = {
        lifecycle   = "persistent"
        scalability = "steady"
      }
    }
    rapid = {
      auto_scaling_enabled = true
      max_count            = 10
      min_count            = 0
      mode                 = "User"
      os_disk_size_gb      = 100
      os_sku               = "AzureLinux"
      vm_size              = "Standard_D16ads_v6"
      zones                = ["1", "2"]
      node_labels = {
        lifecycle   = "ephemeral"
        scalability = "rapid"
      }
      node_taints = ["scalability=rapid:NoSchedule", "lifecycle=ephemeral:NoSchedule"]
      upgrade_settings = {
        max_surge = "10%"
      }
    }
  }

  kata_node_pool_settings = {
    kata = {
      auto_scaling_enabled = true
      max_count            = 10
      max_pods             = 30
      min_count            = 0
      os_disk_size_gb      = 100
      vm_size              = "Standard_D8s_v5"
      zones                = ["1", "2"]
      upgrade_settings = {
        max_surge                 = "30%"
        drain_timeout_in_minutes  = 30
        undrainable_node_behavior = "Cordon"
      }
    }
  }
}

run "uat_caller_defaults_unchanged" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.identity[0].type == "SystemAssigned"
    error_message = "Without control_plane_identity the cluster identity must stay SystemAssigned."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.identity[0].identity_ids == null
    error_message = "Without control_plane_identity the cluster identity must not set identity_ids."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.network_profile[0].pod_cidr == "192.0.2.0/24"
    error_message = "Without network_profile.pod_cidr the module must leave pod_cidr unset."
  }

  assert {
    condition     = alltrue([for pool in azurerm_kubernetes_cluster_node_pool.node_pool : pool.node_count == 999])
    error_message = "Without node_count the module must leave node_count unset on every node pool."
  }

  assert {
    condition     = azurerm_kubernetes_cluster_node_pool.kata_node_pool["kata"].node_count == 999
    error_message = "Without node_count the module must leave node_count unset on the kata node pool."
  }

  assert {
    condition     = local.grafana_name == "aks-unique-uat0-grafana"
    error_message = "Without grafana_name the Grafana name must stay the first 15 characters of cluster_name followed by -grafana."
  }

  assert {
    condition     = length(azurerm_dashboard_grafana.grafana) == 0
    error_message = "The UAT caller does not enable Grafana, so no Grafana instance may be planned."
  }
}

run "simple_example_defaults_unchanged" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    cluster_name             = "aks-cluster"
    default_action_group_ids = null
    kata_node_pool_settings  = {}

    network_profile = {
      network_plugin          = "azure"
      outbound_ip_address_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/aks-rg/providers/Microsoft.Network/publicIPAddresses/aks-ingress-pip"]
    }

    node_pool_settings = {
      stable = {
        node_labels          = { app = "stable" }
        node_taints          = ["app=stable:NoSchedule"]
        auto_scaling_enabled = false
        mode                 = "User"
        zones                = ["1"]
        vm_size              = "Standard_D2s_v6"
        os_disk_size_gb      = 30
        upgrade_settings = {
          max_surge = "1"
        }
      }
    }
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.identity[0].type == "SystemAssigned" && azurerm_kubernetes_cluster.cluster.identity[0].identity_ids == null
    error_message = "The simple example must keep a SystemAssigned identity without identity_ids."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.network_profile[0].pod_cidr == "192.0.2.0/24"
    error_message = "The simple example must leave pod_cidr unset."
  }

  assert {
    condition     = azurerm_kubernetes_cluster_node_pool.node_pool["stable"].node_count == 999
    error_message = "A fixed pool without node_count must leave node_count unset, as before."
  }

  assert {
    condition     = local.grafana_name == "aks-cluster-grafana"
    error_message = "A cluster_name shorter than 15 characters must give <cluster_name>-grafana."
  }
}

run "node_count_reaches_node_pools" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    node_pool_settings = {
      fixed = {
        auto_scaling_enabled = false
        node_count           = 3
        mode                 = "User"
        node_labels          = {}
        node_taints          = []
        os_disk_size_gb      = 100
        vm_size              = "Standard_D8ads_v6"
        zones                = ["1", "2"]
        upgrade_settings = {
          max_surge = "1"
        }
      }
      unset = {
        auto_scaling_enabled = false
        mode                 = "User"
        node_labels          = {}
        node_taints          = []
        os_disk_size_gb      = 100
        vm_size              = "Standard_D8ads_v6"
        zones                = ["1", "2"]
        upgrade_settings = {
          max_surge = "1"
        }
      }
    }

    kata_node_pool_settings = {
      kfixed = {
        auto_scaling_enabled = false
        node_count           = 2
        os_disk_size_gb      = 100
        vm_size              = "Standard_D8s_v5"
        zones                = ["1", "2"]
        upgrade_settings = {
          max_surge = "1"
        }
      }
      kunset = {
        auto_scaling_enabled = false
        os_disk_size_gb      = 100
        vm_size              = "Standard_D8s_v5"
        zones                = ["1", "2"]
        upgrade_settings = {
          max_surge = "1"
        }
      }
    }
  }

  assert {
    condition     = azurerm_kubernetes_cluster_node_pool.node_pool["fixed"].node_count == 3
    error_message = "node_pool_settings.node_count must reach the node pool."
  }

  assert {
    condition     = azurerm_kubernetes_cluster_node_pool.node_pool["unset"].node_count == 999
    error_message = "A null node_pool_settings.node_count must leave node_count unset."
  }

  assert {
    condition     = azurerm_kubernetes_cluster_node_pool.kata_node_pool["kfixed"].node_count == 2
    error_message = "kata_node_pool_settings.node_count must reach the kata node pool."
  }

  assert {
    condition     = azurerm_kubernetes_cluster_node_pool.kata_node_pool["kunset"].node_count == 999
    error_message = "A null kata_node_pool_settings.node_count must leave node_count unset."
  }
}

run "negative_node_count_rejected" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    node_pool_settings = {
      fixed = {
        auto_scaling_enabled = false
        node_count           = -1
        mode                 = "User"
        node_labels          = {}
        node_taints          = []
        os_disk_size_gb      = 100
        vm_size              = "Standard_D8ads_v6"
        zones                = ["1", "2"]
        upgrade_settings = {
          max_surge = "1"
        }
      }
    }
    kata_node_pool_settings = {
      kfixed = {
        auto_scaling_enabled = false
        node_count           = -1
        os_disk_size_gb      = 100
        vm_size              = "Standard_D8s_v5"
        zones                = ["1", "2"]
        upgrade_settings = {
          max_surge = "1"
        }
      }
    }
  }

  expect_failures = [var.node_pool_settings, var.kata_node_pool_settings]
}

run "grafana_name_overrides_derived_name" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    grafana_name = "grafana-unique-uat01"
    azure_prometheus_grafana_monitor = {
      enabled                = true
      azure_monitor_location = "switzerlandnorth"
      azure_monitor_rg_name  = "rg-unique-uat01-core"
    }
  }

  assert {
    condition     = azurerm_dashboard_grafana.grafana[0].name == "grafana-unique-uat01"
    error_message = "grafana_name must be used as the Grafana name."
  }
}

run "derived_grafana_name_when_enabled" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    azure_prometheus_grafana_monitor = {
      enabled                = true
      azure_monitor_location = "switzerlandnorth"
      azure_monitor_rg_name  = "rg-unique-uat01-core"
    }
  }

  assert {
    condition     = azurerm_dashboard_grafana.grafana[0].name == "aks-unique-uat0-grafana"
    error_message = "Without grafana_name the Grafana name must stay the first 15 characters of cluster_name followed by -grafana."
  }
}

run "invalid_grafana_name_rejected" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    grafana_name = "1-starts-with-a-digit"
  }

  expect_failures = [var.grafana_name]
}

run "user_assigned_identity_used" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    control_plane_identity = {
      type         = "UserAssigned"
      identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-unique-uat01-core/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-aks-unique-uat01"]
    }
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.identity[0].type == "UserAssigned"
    error_message = "control_plane_identity.type must reach the cluster identity block."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.identity[0].identity_ids == toset(["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-unique-uat01-core/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-aks-unique-uat01"])
    error_message = "control_plane_identity.identity_ids must reach the cluster identity block."
  }
}

run "system_assigned_identity_sends_no_ids" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    control_plane_identity = {
      type         = "SystemAssigned"
      identity_ids = []
    }
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.identity[0].type == "SystemAssigned"
    error_message = "An explicit SystemAssigned control_plane_identity must give a SystemAssigned cluster identity."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.identity[0].identity_ids == null
    error_message = "SystemAssigned must send identity_ids as null, not as an empty set."
  }
}

run "user_assigned_identity_rejects_two_ids" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    control_plane_identity = {
      type = "UserAssigned"
      identity_ids = [
        "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/one",
        "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/two",
      ]
    }
  }

  expect_failures = [var.control_plane_identity]
}

run "unknown_identity_type_rejected" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    control_plane_identity = {
      type = "SystemAssigned, UserAssigned"
    }
  }

  expect_failures = [var.control_plane_identity]
}

run "pod_cidr_reaches_overlay_network_profile" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    network_profile = {
      network_plugin      = "azure"
      network_plugin_mode = "overlay"
      network_data_plane  = "cilium"
      network_policy      = "cilium"
      outbound_type       = "userAssignedNATGateway"
      pod_cidr            = "10.100.0.0/16"
    }
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.network_profile[0].pod_cidr == "10.100.0.0/16"
    error_message = "network_profile.pod_cidr must reach the cluster network profile with overlay."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.network_profile[0].network_plugin_mode == "overlay"
    error_message = "network_plugin_mode must stay overlay."
  }
}

run "overlay_without_pod_cidr_leaves_it_unset" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    network_profile = {
      network_plugin      = "azure"
      network_plugin_mode = "overlay"
      network_data_plane  = "cilium"
      network_policy      = "cilium"
      outbound_type       = "userAssignedNATGateway"
    }
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.network_profile[0].pod_cidr == "192.0.2.0/24"
    error_message = "Overlay without pod_cidr must leave pod_cidr unset (Azure default)."
  }
}
