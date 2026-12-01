# Plan-time checks for the settings that are fixed when a cluster or node pool is created:
# disk_encryption_set_id, kubelet_identity, max_pods, os_disk_type and host_encryption_enabled
# on the pools, the LocalDNS profile per pool and the ACNS security settings (policy level and
# WireGuard transit encryption).
#
# Like inputs.tftest.hcl, the runs plan tests/fixtures/plan (every module file except outputs.tf)
# so the assertions can read the module's resources and locals directly.
#
# default_node_pool.max_pods is optional and computed in azurerm. The override fills it with the
# sentinel 999 during plan only when the module leaves it unset, so 999 means "not set by the
# module". host_encryption_enabled, os_disk_type and disk_encryption_set_id are optional without
# computed, so null in the plan means the module did not send them.
mock_provider "azurerm" {}
mock_provider "azapi" {}

override_resource {
  target          = azurerm_kubernetes_cluster.cluster
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-unique-uat01-core/providers/Microsoft.ContainerService/managedClusters/aks-unique-uat01"
    default_node_pool = {
      max_pods = 999
    }
  }
}

# Shape of the existing UAT caller (module pinned at 7336995): Azure CNI with Cilium and ACNS,
# no overlay, NAT gateway egress, auto scaling user pools, one Kata pool and none of the new
# inputs.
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

run "uat_caller_creation_bound_defaults_unchanged" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.disk_encryption_set_id == null
    error_message = "Without disk_encryption_set_id the cluster must not set a Disk Encryption Set."
  }

  assert {
    condition     = length(azurerm_kubernetes_cluster.cluster.kubelet_identity) == 0
    error_message = "Without kubelet_identity the cluster must not send a kubelet_identity block."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.default_node_pool[0].max_pods == 999
    error_message = "Without default_node_pool.max_pods the module must leave max_pods unset on the default pool."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.default_node_pool[0].os_disk_type == null && azurerm_kubernetes_cluster.cluster.default_node_pool[0].host_encryption_enabled == null
    error_message = "Without the new default_node_pool settings the default pool must not send os_disk_type or host_encryption_enabled."
  }

  assert {
    condition = alltrue([
      for pool in concat(values(azurerm_kubernetes_cluster_node_pool.node_pool), values(azurerm_kubernetes_cluster_node_pool.kata_node_pool)) :
      pool.os_disk_type == null && pool.host_encryption_enabled == null
    ])
    error_message = "Without the new pool settings no node pool may send os_disk_type or host_encryption_enabled."
  }

  assert {
    condition     = length(azapi_update_resource.node_pool_local_dns) == 0
    error_message = "Without local_dns_mode the module must not change the LocalDNS profile of any pool."
  }

  assert {
    condition     = length(azapi_update_resource.advanced_networking_security) == 0
    error_message = "With ACNS on but without advanced_networking_security the module must not touch the ACNS security settings."
  }
}

# Shape of a green cluster: overlay with Cilium and ACNS, node auto provisioning, user-assigned
# control plane and kubelet identities, OS disks encrypted with a Disk Encryption Set, and an
# ephemeral, host-encrypted system pool with LocalDNS.
run "green_settings_reach_cluster_and_pools" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    cluster_name            = "aks-unique-uat01-v2"
    node_rg_name            = "MC-aks-unique-uat01-v2"
    default_subnet_pods_id  = null
    disk_encryption_set_id  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-unique-uat01-core/providers/Microsoft.Compute/diskEncryptionSets/des-unique-uat01-v2"
    node_pool_settings      = {}
    kubernetes_version      = "1.37.1"
    resource_group_location = "switzerlandnorth"

    segregated_node_and_pod_subnets_enabled = false

    control_plane_identity = {
      type         = "UserAssigned"
      identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-unique-uat01-core/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-aks-unique-uat01-v2"]
    }

    kubelet_identity = {
      client_id                 = "11111111-1111-1111-1111-111111111111"
      object_id                 = "22222222-2222-2222-2222-222222222222"
      user_assigned_identity_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-unique-uat01-core/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-aks-unique-uat01-v2-kubelet"
    }

    node_autoscaling = {
      mode = "node-auto-provisioning"
      node_auto_provisioning = {
        default_node_pools = "Auto"
      }
    }

    default_node_pool = {
      vm_size                 = "Standard_D4ads_v6"
      node_count              = 2
      max_pods                = 110
      os_disk_size_gb         = 100
      os_disk_type            = "Ephemeral"
      os_sku                  = "AzureLinux"
      host_encryption_enabled = true
      local_dns_mode          = "Preferred"
      zones                   = ["1", "2", "3"]
    }

    network_profile = {
      network_plugin              = "azure"
      network_plugin_mode         = "overlay"
      network_data_plane          = "cilium"
      network_policy              = "cilium"
      pod_cidr                    = "10.244.0.0/16"
      advanced_networking_enabled = true
      outbound_type               = "userAssignedNATGateway"
      advanced_networking_security = {
        advanced_network_policies = "L7"
      }
    }

    kata_node_pool_settings = {
      kata = {
        auto_scaling_enabled    = false
        node_count              = 1
        max_pods                = 30
        os_disk_size_gb         = 100
        os_disk_type            = "Ephemeral"
        host_encryption_enabled = true
        local_dns_mode          = "Preferred"
        vm_size                 = "Standard_D8s_v5"
        zones                   = ["1"]
        upgrade_settings = {
          max_surge = "1"
        }
      }
    }
  }

  assert {
    condition     = azurerm_kubernetes_cluster.cluster.disk_encryption_set_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-unique-uat01-core/providers/Microsoft.Compute/diskEncryptionSets/des-unique-uat01-v2"
    error_message = "disk_encryption_set_id must reach the cluster."
  }

  assert {
    condition = (
      length(azurerm_kubernetes_cluster.cluster.kubelet_identity) == 1 &&
      azurerm_kubernetes_cluster.cluster.kubelet_identity[0].client_id == "11111111-1111-1111-1111-111111111111" &&
      azurerm_kubernetes_cluster.cluster.kubelet_identity[0].object_id == "22222222-2222-2222-2222-222222222222" &&
      azurerm_kubernetes_cluster.cluster.kubelet_identity[0].user_assigned_identity_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-unique-uat01-core/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-aks-unique-uat01-v2-kubelet"
    )
    error_message = "kubelet_identity must reach the kubelet_identity block of the cluster."
  }

  assert {
    condition = (
      azurerm_kubernetes_cluster.cluster.default_node_pool[0].max_pods == 110 &&
      azurerm_kubernetes_cluster.cluster.default_node_pool[0].os_disk_type == "Ephemeral" &&
      azurerm_kubernetes_cluster.cluster.default_node_pool[0].host_encryption_enabled == true &&
      azurerm_kubernetes_cluster.cluster.default_node_pool[0].zones == toset(["1", "2", "3"])
    )
    error_message = "max_pods, os_disk_type, host_encryption_enabled and zones must reach the default pool."
  }

  assert {
    condition = (
      azurerm_kubernetes_cluster_node_pool.kata_node_pool["kata"].os_disk_type == "Ephemeral" &&
      azurerm_kubernetes_cluster_node_pool.kata_node_pool["kata"].host_encryption_enabled == true
    )
    error_message = "os_disk_type and host_encryption_enabled must reach the kata pool."
  }

  assert {
    condition     = toset(keys(azapi_update_resource.node_pool_local_dns)) == toset(["default", "kata"])
    error_message = "LocalDNS must be set on exactly the pools that set local_dns_mode."
  }

  assert {
    condition = alltrue([
      for name, update in azapi_update_resource.node_pool_local_dns :
      update.type == "Microsoft.ContainerService/managedClusters/agentPools@2026-01-01" &&
      update.resource_id == "${azurerm_kubernetes_cluster.cluster.id}/agentPools/${name}" &&
      update.body.properties.localDNSProfile.mode == "Preferred"
    ])
    error_message = "Each LocalDNS update must target its own agent pool with the requested mode."
  }

  assert {
    condition = (
      length(azapi_update_resource.advanced_networking_security) == 1 &&
      azapi_update_resource.advanced_networking_security[0].type == "Microsoft.ContainerService/managedClusters@2026-01-01" &&
      azapi_update_resource.advanced_networking_security[0].resource_id == azurerm_kubernetes_cluster.cluster.id
    )
    error_message = "advanced_networking_security must create one update of the cluster."
  }

  assert {
    condition     = azapi_update_resource.advanced_networking_security[0].body.properties.networkProfile.advancedNetworking.security.advancedNetworkPolicies == "L7"
    error_message = "advanced_network_policies must reach the ACNS security settings."
  }

  assert {
    condition     = azapi_update_resource.advanced_networking_security[0].body.properties.networkProfile.advancedNetworking.security.transitEncryption.type == "WireGuard"
    error_message = "Transit encryption must default to WireGuard once advanced_networking_security is set."
  }
}

run "transit_encryption_opt_out_writes_none" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    network_profile = {
      network_plugin              = "azure"
      network_data_plane          = "cilium"
      network_policy              = "cilium"
      advanced_networking_enabled = true
      outbound_type               = "userAssignedNATGateway"
      advanced_networking_security = {
        advanced_network_policies  = "FQDN"
        transit_encryption_enabled = false
      }
    }
  }

  assert {
    condition     = azapi_update_resource.advanced_networking_security[0].body.properties.networkProfile.advancedNetworking.security.transitEncryption.type == "None"
    error_message = "transit_encryption_enabled = false must write None."
  }

  assert {
    condition     = azapi_update_resource.advanced_networking_security[0].body.properties.networkProfile.advancedNetworking.security.advancedNetworkPolicies == "FQDN"
    error_message = "advanced_network_policies must reach the ACNS security settings."
  }
}

run "local_dns_only_on_pools_that_set_it" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    node_pool_settings = {
      steady = {
        auto_scaling_enabled = true
        max_count            = 10
        min_count            = 2
        mode                 = "User"
        node_labels          = {}
        node_taints          = []
        os_disk_size_gb      = 100
        local_dns_mode       = "Disabled"
        vm_size              = "Standard_D8ads_v6"
        zones                = ["1", "2"]
        upgrade_settings = {
          max_surge = "1"
        }
      }
      rapid = {
        auto_scaling_enabled = true
        max_count            = 10
        min_count            = 0
        mode                 = "User"
        node_labels          = {}
        node_taints          = []
        os_disk_size_gb      = 100
        vm_size              = "Standard_D16ads_v6"
        zones                = ["1", "2"]
        upgrade_settings = {
          max_surge = "10%"
        }
      }
    }
  }

  assert {
    condition     = toset(keys(azapi_update_resource.node_pool_local_dns)) == toset(["steady"])
    error_message = "Only the pool with local_dns_mode may get a LocalDNS update."
  }

  assert {
    condition     = azapi_update_resource.node_pool_local_dns["steady"].body.properties.localDNSProfile.mode == "Disabled"
    error_message = "local_dns_mode must reach the LocalDNS profile of its pool."
  }

  assert {
    condition     = length(azapi_update_resource.advanced_networking_security) == 0
    error_message = "LocalDNS on a pool must not touch the ACNS security settings."
  }
}

run "spot_pool_settings_reach_pool" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    spot_node_pool_settings = {
      spot = {
        auto_scaling_enabled    = true
        max_count               = 3
        min_count               = 0
        os_disk_size_gb         = 100
        os_disk_type            = "Ephemeral"
        host_encryption_enabled = true
        local_dns_mode          = "Required"
        vm_size                 = "Standard_D8ads_v6"
        zones                   = ["1"]
        upgrade_settings = {
          max_surge = "1"
        }
      }
    }
  }

  assert {
    condition = (
      azurerm_kubernetes_cluster_node_pool.spot_node_pool["spot"].os_disk_type == "Ephemeral" &&
      azurerm_kubernetes_cluster_node_pool.spot_node_pool["spot"].host_encryption_enabled == true &&
      azapi_update_resource.node_pool_local_dns["spot"].body.properties.localDNSProfile.mode == "Required"
    )
    error_message = "os_disk_type, host_encryption_enabled and local_dns_mode must reach the spot pool."
  }
}

run "default_max_pods_below_system_minimum_rejected" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    default_node_pool = {
      min_count = 2
      max_count = 5
      max_pods  = 20
    }
  }

  expect_failures = [var.default_node_pool]
}

run "default_max_pods_above_limit_rejected" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    default_node_pool = {
      min_count = 2
      max_count = 5
      max_pods  = 251
    }
  }

  expect_failures = [var.default_node_pool]
}

run "default_os_disk_type_rejected" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    default_node_pool = {
      min_count    = 2
      max_count    = 5
      os_disk_type = "Premium"
    }
  }

  expect_failures = [var.default_node_pool]
}

run "default_local_dns_mode_rejected" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    default_node_pool = {
      min_count      = 2
      max_count      = 5
      local_dns_mode = "Enabled"
    }
  }

  expect_failures = [var.default_node_pool]
}

run "node_pool_os_disk_type_rejected" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    node_pool_settings = {
      steady = {
        auto_scaling_enabled = true
        max_count            = 10
        min_count            = 2
        mode                 = "User"
        node_labels          = {}
        node_taints          = []
        os_disk_size_gb      = 100
        os_disk_type         = "Temporary"
        vm_size              = "Standard_D8ads_v6"
        zones                = ["1", "2"]
        upgrade_settings = {
          max_surge = "1"
        }
      }
    }
  }

  expect_failures = [var.node_pool_settings]
}

run "node_pool_local_dns_mode_rejected" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    node_pool_settings = {
      steady = {
        auto_scaling_enabled = true
        max_count            = 10
        min_count            = 2
        mode                 = "User"
        node_labels          = {}
        node_taints          = []
        os_disk_size_gb      = 100
        local_dns_mode       = "preferred"
        vm_size              = "Standard_D8ads_v6"
        zones                = ["1", "2"]
        upgrade_settings = {
          max_surge = "1"
        }
      }
    }
  }

  expect_failures = [var.node_pool_settings]
}

run "spot_pool_os_disk_type_rejected" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    spot_node_pool_settings = {
      spot = {
        auto_scaling_enabled = true
        max_count            = 3
        min_count            = 0
        os_disk_size_gb      = 100
        os_disk_type         = "Ephemeral-NVMe"
        vm_size              = "Standard_D8ads_v6"
        zones                = ["1"]
        upgrade_settings = {
          max_surge = "1"
        }
      }
    }
  }

  expect_failures = [var.spot_node_pool_settings]
}

run "kata_pool_local_dns_mode_rejected" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    kata_node_pool_settings = {
      kata = {
        auto_scaling_enabled = true
        max_count            = 10
        min_count            = 0
        os_disk_size_gb      = 100
        local_dns_mode       = "On"
        vm_size              = "Standard_D8s_v5"
        zones                = ["1", "2"]
        upgrade_settings = {
          max_surge = "30%"
        }
      }
    }
  }

  expect_failures = [var.kata_node_pool_settings]
}

run "disk_encryption_set_id_must_be_a_des" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    disk_encryption_set_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-unique-uat01-sens/providers/Microsoft.KeyVault/vaults/kv-sens/keys/cmk-disks"
  }

  expect_failures = [var.disk_encryption_set_id]
}

run "kubelet_identity_requires_user_assigned_control_plane" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    kubelet_identity = {
      client_id                 = "11111111-1111-1111-1111-111111111111"
      object_id                 = "22222222-2222-2222-2222-222222222222"
      user_assigned_identity_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-kubelet"
    }
  }

  expect_failures = [var.kubelet_identity]
}

run "kubelet_identity_ids_must_be_well_formed" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    control_plane_identity = {
      type         = "UserAssigned"
      identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-aks"]
    }

    kubelet_identity = {
      client_id                 = "id-kubelet"
      object_id                 = "22222222-2222-2222-2222-222222222222"
      user_assigned_identity_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Compute/diskEncryptionSets/des"
    }
  }

  expect_failures = [var.kubelet_identity]
}

run "advanced_networking_security_requires_acns" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    network_profile = {
      network_plugin     = "azure"
      network_data_plane = "cilium"
      network_policy     = "cilium"
      outbound_type      = "userAssignedNATGateway"
      advanced_networking_security = {
        advanced_network_policies = "L7"
      }
    }
  }

  expect_failures = [var.network_profile]
}

run "advanced_network_policies_must_be_fqdn_or_l7" {
  command = plan

  module {
    source = "./tests/fixtures/plan"
  }

  variables {
    network_profile = {
      network_plugin              = "azure"
      network_data_plane          = "cilium"
      network_policy              = "cilium"
      advanced_networking_enabled = true
      outbound_type               = "userAssignedNATGateway"
      advanced_networking_security = {
        advanced_network_policies = "L4"
      }
    }
  }

  expect_failures = [var.network_profile]
}
