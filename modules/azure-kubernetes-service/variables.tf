variable "cluster_name" {
  description = "The name of the Kubernetes cluster."
  type        = string
  validation {
    condition     = length(var.cluster_name) > 0
    error_message = "The cluster name must not be empty."
  }
}

variable "resource_group_location" {
  description = "The location of the resource group."
  type        = string
  validation {
    condition     = length(var.resource_group_location) > 0
    error_message = "The resource group location must not be empty."
  }
}

variable "resource_group_name" {
  description = "The name of the resource group."
  type        = string
  validation {
    condition     = length(var.resource_group_name) > 0
    error_message = "The resource group name must not be empty."
  }
}

variable "kubernetes_version" {
  description = "The Kubernetes version to use for the AKS cluster. If not specified (null), the latest stable version will be used and version changes will be ignored. If specified, version changes will be tracked."
  type        = string
  default     = null
}

variable "maintenance_window_day" {
  description = "The day of the maintenance window."
  type        = string
  default     = "Sunday"

  validation {
    condition     = contains(["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"], var.maintenance_window_day)
    error_message = "The maintenance window day must be a valid day of the week."
  }
}

variable "maintenance_window_start" {
  description = "The start hour of the maintenance window."
  type        = number
  default     = 16

  validation {
    condition     = var.maintenance_window_start >= 0 && var.maintenance_window_start <= 23
    error_message = "The maintenance window start hour must be between 0 and 23."
  }
}

variable "maintenance_window_end" {
  description = "The end hour of the maintenance window."
  type        = number
  default     = 23

  validation {
    condition     = var.maintenance_window_end >= 0 && var.maintenance_window_end <= 23
    error_message = "The maintenance window end hour must be between 0 and 23."
  }
}

variable "max_surge" {
  description = "The maximum number of nodes to surge during upgrades."
  type        = number
  default     = 1

  validation {
    condition     = var.max_surge >= 1
    error_message = "The maximum number of nodes to surge during upgrades must be at least 1."
  }
}

variable "drain_timeout_in_minutes" {
  description = "Maximum minutes AKS will wait for pods on a node to drain during an upgrade. AKS uses a short internal default (~6 min) which is too tight for slow-to-evict workloads (Kata-VM, large stateful pods, custom controllers). Range 0-1440."
  type        = number
  default     = null

  validation {
    condition     = var.drain_timeout_in_minutes == null || (try(var.drain_timeout_in_minutes, 0) >= 0 && try(var.drain_timeout_in_minutes, 0) <= 1440)
    error_message = "drain_timeout_in_minutes must be between 0 and 1440 (or null to use the AKS default)."
  }
}

variable "node_soak_duration_in_minutes" {
  description = "Time AKS waits after a new node becomes Ready before moving on to the next node during an upgrade. Range 0-30."
  type        = number
  default     = null

  validation {
    condition     = var.node_soak_duration_in_minutes == null || (try(var.node_soak_duration_in_minutes, 0) >= 0 && try(var.node_soak_duration_in_minutes, 0) <= 30)
    error_message = "node_soak_duration_in_minutes must be between 0 and 30 (or null to use the AKS default)."
  }
}

variable "undrainable_node_behavior" {
  description = "What AKS does when a node can't be drained within the timeout (default_node_pool only). \"Schedule\" (AKS default) fails the upgrade. \"Cordon\" leaves the node cordoned and continues so one stuck workload doesn't block the whole upgrade. Set per-pool via *_node_pool_settings.upgrade_settings.undrainable_node_behavior for user pools."
  type        = string
  default     = null

  validation {
    condition     = var.undrainable_node_behavior == null || contains(["Cordon", "Schedule"], coalesce(var.undrainable_node_behavior, "null"))
    error_message = "undrainable_node_behavior must be \"Cordon\", \"Schedule\", or null."
  }
}

variable "api_server_authorized_ip_ranges" {
  description = "The IP ranges that are allowed to access the Kubernetes API server."
  type        = list(string)
  default     = null

}

variable "node_rg_name" {
  description = "The name of the node resource group for the AKS cluster."
  type        = string
  validation {
    condition     = length(var.node_rg_name) > 0
    error_message = "The node resource group name must not be empty."
  }
}

variable "default_node_pool" {
  description = "Default system node pool configuration."
  type = object({
    vm_size                     = optional(string, "Standard_D2s_v5")
    node_count                  = optional(number)
    min_count                   = optional(number)
    max_count                   = optional(number)
    os_disk_size_gb             = optional(number, 100)
    os_sku                      = optional(string)
    zones                       = optional(list(string), ["1", "3"])
    temporary_name_for_rotation = optional(string, "defaultrepl")
  })
  default = {
    min_count = 2
    max_count = 5
  }

  validation {
    condition     = length(var.default_node_pool.vm_size) > 0
    error_message = "default_node_pool.vm_size must not be empty."
  }

  validation {
    condition     = var.default_node_pool.node_count == null || var.default_node_pool.node_count >= 1
    error_message = "default_node_pool.node_count must be at least 1 when set."
  }

  validation {
    condition     = var.default_node_pool.min_count == null || var.default_node_pool.min_count >= 1
    error_message = "default_node_pool.min_count must be at least 1 when set."
  }

  validation {
    condition     = var.default_node_pool.max_count == null || var.default_node_pool.max_count >= 1
    error_message = "default_node_pool.max_count must be at least 1 when set."
  }

  validation {
    condition     = var.default_node_pool.os_disk_size_gb >= 30
    error_message = "default_node_pool.os_disk_size_gb must be at least 30 GB."
  }

  validation {
    condition     = var.default_node_pool.os_sku == null || contains(["AzureLinux", "AzureLinux3", "Ubuntu", "Ubuntu2204", "Ubuntu2404"], var.default_node_pool.os_sku)
    error_message = "default_node_pool.os_sku must be one of AzureLinux, AzureLinux3, Ubuntu, Ubuntu2204, or Ubuntu2404."
  }

  validation {
    condition     = var.node_autoscaling.mode != "cluster-autoscaler" || (var.default_node_pool.min_count != null && var.default_node_pool.max_count != null && var.default_node_pool.min_count <= var.default_node_pool.max_count)
    error_message = "default_node_pool.min_count and default_node_pool.max_count are required for cluster-autoscaler mode, and min_count must be less than or equal to max_count."
  }

  validation {
    condition     = var.node_autoscaling.mode == "cluster-autoscaler" || var.default_node_pool.node_count != null
    error_message = "default_node_pool.node_count is required when node_autoscaling.mode is node-auto-provisioning or none."
  }
}

variable "node_autoscaling" {
  description = "Cluster node autoscaling mode. Use cluster-autoscaler for managed node pool autoscaling, node-auto-provisioning for AKS NAP, or none for fixed pools only."
  type = object({
    mode = optional(string, "cluster-autoscaler")
    node_auto_provisioning = optional(object({
      default_node_pools = optional(string, "None")
    }), {})
    profile = optional(object({
      max_graceful_termination_sec     = optional(number, 14400)
      skip_nodes_with_local_storage    = optional(bool, false)
      expander                         = optional(string, "least-waste")
      scale_down_unneeded              = optional(string, "10m")
      scale_down_delay_after_delete    = optional(string, "120s")
      scale_down_utilization_threshold = optional(number, 0.6)
    }), {})
  })
  default = {
    mode = "cluster-autoscaler"
  }

  validation {
    condition     = contains(["cluster-autoscaler", "node-auto-provisioning", "none"], var.node_autoscaling.mode)
    error_message = "node_autoscaling.mode must be cluster-autoscaler, node-auto-provisioning, or none."
  }

  validation {
    condition     = contains(["Auto", "None"], var.node_autoscaling.node_auto_provisioning.default_node_pools)
    error_message = "node_autoscaling.node_auto_provisioning.default_node_pools must be Auto or None."
  }

  validation {
    condition     = contains(["least-waste", "random", "most-pods", "priority"], var.node_autoscaling.profile.expander)
    error_message = "node_autoscaling.profile.expander must be one of: least-waste, random, most-pods, priority."
  }

  validation {
    condition     = can(regex("^[0-9]+s$", var.node_autoscaling.profile.scale_down_delay_after_delete))
    error_message = "node_autoscaling.profile.scale_down_delay_after_delete must be in seconds format (e.g. \"120s\"). The Azure AKS API rejects minute-format values for this parameter — it uses the same unit as scan-interval."
  }

  validation {
    condition = !contains(["node-auto-provisioning", "none"], var.node_autoscaling.mode) ? true : alltrue([
      for k, v in var.node_pool_settings : v.auto_scaling_enabled == false
    ])
    error_message = "When node_autoscaling.mode is node-auto-provisioning or none, all node_pool_settings entries must have auto_scaling_enabled = false."
  }

  validation {
    condition = !contains(["node-auto-provisioning", "none"], var.node_autoscaling.mode) ? true : alltrue([
      for k, v in var.spot_node_pool_settings : v.auto_scaling_enabled == false
    ])
    error_message = "When node_autoscaling.mode is node-auto-provisioning or none, all spot_node_pool_settings entries must have auto_scaling_enabled = false."
  }

  validation {
    condition = !contains(["node-auto-provisioning", "none"], var.node_autoscaling.mode) ? true : alltrue([
      for k, v in var.kata_node_pool_settings : v.auto_scaling_enabled == false
    ])
    error_message = "When node_autoscaling.mode is node-auto-provisioning or none, all kata_node_pool_settings entries must have auto_scaling_enabled = false."
  }
}

variable "default_subnet_nodes_id" {
  description = "The ID of the subnet for nodes. Primarily used for the default node pool. For additional node pools, supply subnet settings in the node_pool_settings for more granular control."
  type        = string
}

variable "default_subnet_pods_id" {
  description = "The ID of the subnet for pods. Primarily used for the default node pool. If not provided, the node subnet will be used for pods. While this can be null for backwards compatibility, segregating pods and nodes into separate subnets is recommended for production environments. For additional node pools, supply subnet settings in the node_pool_settings for more granular control."
  type        = string
  default     = null
}

variable "segregated_node_and_pod_subnets_enabled" {
  description = "Some legacy or smaller clusters might not want to split nodes and pods into different subnets. Falsifying this will force the module to only use 1 subnet for both nodes and pods. It is not recommended for production use cases."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags to apply to resources."
  type        = map(string)
  default     = {}
}

variable "log_analytics_workspace" {
  description = "The Log Analytics workspace for Container Insights (data_plane_logs). Diagnostic settings take their destinations from diagnostic_settings."
  type = object({
    id                  = string
    location            = string
    resource_group_name = string
  })
  default  = null
  nullable = true
}

variable "application_gateway_id" {
  description = "The ID of the Application Gateway."
  type        = string
  default     = null
}

variable "azure_prometheus_grafana_monitor" {
  description = "Specifies a Prometheus-Grafana add-on profile for the Kubernetes Cluster."
  type = object({
    enabled                = bool
    azure_monitor_location = string
    azure_monitor_rg_name  = string
    grafana_major_version  = optional(number, 13)
    identity = optional(object({
      type         = string
      identity_ids = optional(list(string))
      }), {
      type = "SystemAssigned"
    })
  })
  default = {
    enabled                = false
    azure_monitor_location = "westeurope"
    grafana_major_version  = 13
    azure_monitor_rg_name  = "monitor-rg"
    identity = {
      type = "SystemAssigned"
    }
  }
}

variable "tenant_id" {
  description = "The tenant ID for the Azure subscription."
  type        = string
  validation {
    condition     = length(var.tenant_id) > 0
    error_message = "The tenant ID must not be empty."
  }

}

variable "diagnostic_settings" {
  description = <<-EOT
    Azure Monitor diagnostic settings on the cluster, keyed by setting name. Each setting sends its
    resource logs and metrics, without an agent, to one or more destinations. Use one setting per destination, for
    example operational logs to the tenant workspace and kube-audit-admin to a Sentinel workspace.
    Empty by default: nothing is sent.

    - log_analytics_workspace_id, log_analytics_destination_type ("Dedicated" or "AzureDiagnostics"),
      storage_account_id, eventhub_authorization_rule_id and eventhub_name: destinations; at least one.
    - log_categories: resource log categories, checked against the categories the cluster supports, for example
      cluster-autoscaler, karpenter-events, kube-audit-admin.
    - log_category_groups: category groups, "audit" or "allLogs".
    - metrics: metric categories, for example "AllMetrics".

    Azure allows at most five settings per resource.
    See https://learn.microsoft.com/en-gb/azure/aks/monitor-aks-reference#resource-logs
  EOT
  type = map(object({
    log_analytics_workspace_id     = optional(string)
    log_analytics_destination_type = optional(string, "Dedicated")
    storage_account_id             = optional(string)
    eventhub_authorization_rule_id = optional(string)
    eventhub_name                  = optional(string)
    log_categories                 = optional(list(string), [])
    log_category_groups            = optional(list(string), [])
    metrics                        = optional(list(string), [])
  }))
  default  = {}
  nullable = false

  validation {
    condition     = length(var.diagnostic_settings) <= 5
    error_message = "diagnostic_settings: Azure allows at most five diagnostic settings per resource."
  }

  validation {
    condition = alltrue([
      for s in values(var.diagnostic_settings) :
      s.log_analytics_workspace_id != null || s.storage_account_id != null || s.eventhub_authorization_rule_id != null
    ])
    error_message = "diagnostic_settings: every setting needs a log_analytics_workspace_id, storage_account_id or eventhub_authorization_rule_id."
  }

  validation {
    condition     = alltrue([for s in values(var.diagnostic_settings) : s.eventhub_name == null || s.eventhub_authorization_rule_id != null])
    error_message = "diagnostic_settings: eventhub_name needs eventhub_authorization_rule_id."
  }

  validation {
    condition     = alltrue([for s in values(var.diagnostic_settings) : length(s.log_categories) + length(s.log_category_groups) + length(s.metrics) > 0])
    error_message = "diagnostic_settings: every setting needs at least one log category, log category group or metric."
  }

  validation {
    condition     = alltrue([for s in values(var.diagnostic_settings) : contains(["Dedicated", "AzureDiagnostics"], s.log_analytics_destination_type)])
    error_message = "diagnostic_settings: log_analytics_destination_type must be Dedicated or AzureDiagnostics."
  }

  validation {
    condition     = alltrue(flatten([for s in values(var.diagnostic_settings) : [for g in s.log_category_groups : contains(["audit", "allLogs"], g)]]))
    error_message = "diagnostic_settings: log_category_groups must be audit or allLogs."
  }

  validation {
    condition     = alltrue([for s in values(var.diagnostic_settings) : length(s.log_categories) == 0 || length(s.log_category_groups) == 0])
    error_message = "diagnostic_settings: a setting takes log_categories or log_category_groups, not both; Azure rejects the mix."
  }
}

variable "data_plane_logs" {
  description = <<-EOT
    AKS data-plane telemetry via the Container Insights add-on (the oms_agent AKS profile)
    and a dedicated Data Collection Rule. Covers container logs and/or Cilium network flow
    logs depending on `streams`. Only needed for clusters without a self-hosted
    observability stack (Loki/Alloy/Tailscale) already covering this signal. Defaults to
    disabled. Has no effect when log_analytics_workspace is null.
  EOT
  type = object({
    enabled = optional(bool, false)
    streams = optional(list(string), ["Microsoft-ContainerInsights-Group-Default"])
  })
  default  = {}
  nullable = false

  validation {
    condition     = !var.data_plane_logs.enabled || length(var.data_plane_logs.streams) > 0
    error_message = "data_plane_logs.streams must not be empty when data_plane_logs.enabled is true."
  }
}

variable "node_pool_settings" {
  description = "The settings for the node pools. Note that if you specify a subnet_pods_id for one of the node pools, you must specify it for all node pools."
  type = map(object({
    vm_size                     = string
    min_count                   = optional(number)
    max_count                   = optional(number)
    max_pods                    = optional(number)
    os_disk_size_gb             = number
    os_sku                      = optional(string, "AzureLinux")
    os_type                     = optional(string, "Linux")
    node_labels                 = map(string)
    node_taints                 = list(string)
    auto_scaling_enabled        = bool
    mode                        = string
    zones                       = list(string)
    subnet_nodes_id             = optional(string, null)
    subnet_pods_id              = optional(string, null)
    temporary_name_for_rotation = optional(string, null)
    upgrade_settings = object({
      max_surge                     = string
      drain_timeout_in_minutes      = optional(number)
      node_soak_duration_in_minutes = optional(number)
      undrainable_node_behavior     = optional(string)
    })
  }))
  validation {
    condition = alltrue([
      for k, v in var.node_pool_settings :
      v.upgrade_settings.undrainable_node_behavior == null || contains(["Cordon", "Schedule"], coalesce(v.upgrade_settings.undrainable_node_behavior, "null"))
    ])
    error_message = "node_pool_settings.upgrade_settings.undrainable_node_behavior must be \"Cordon\", \"Schedule\", or null on every node pool."
  }
  default = {}
}

variable "spot_node_pool_settings" {
  description = <<-EOT
    Settings for spot instance node pools. Spot VMs offer unused Azure capacity at
    significant discounts but can be evicted at any time when Azure needs the capacity back.

    The following label and taint are automatically added to every spot pool:
      - Label: kubernetes.azure.com/scalesetpriority=spot
      - Taint: kubernetes.azure.com/scalesetpriority=spot:NoSchedule

    Workloads must tolerate the taint to be scheduled on spot nodes. To prefer spot
    but fall back to regular nodes, use a preferredDuringScheduling node affinity:

      affinity:
        nodeAffinity:
          preferredDuringSchedulingIgnoredDuringExecution:
            - weight: 100
              preference:
                matchExpressions:
                  - key: kubernetes.azure.com/scalesetpriority
                    operator: In
                    values:
                      - spot
      tolerations:
        - key: kubernetes.azure.com/scalesetpriority
          operator: Equal
          value: spot
          effect: NoSchedule

    eviction_policy:
      - "Delete"      (default) - VM and its OS disk are deleted on eviction.
                        Nodes scale back via the autoscaler when capacity returns.
      - "Deallocate"  - VM is stopped and deallocated, keeping the OS disk.
                        Allows faster restart but incurs storage costs for the disk.

    spot_max_price:
      - -1            (default) - Caps at the current on-demand price for the VM SKU.
                        The VM is only evicted for capacity reasons, never for price.
      - positive value - Hard USD-per-hour ceiling (up to 5 decimal places).
                        The VM is evicted when the spot price exceeds this value.

    Spot pools can only run in "User" mode (not "System") and should not host
    workloads that cannot tolerate interruptions (e.g. stateful services without
    checkpointing, single-replica controllers).
  EOT
  type = map(object({
    vm_size                     = string
    min_count                   = optional(number)
    max_count                   = optional(number)
    max_pods                    = optional(number)
    os_disk_size_gb             = number
    os_sku                      = optional(string, "AzureLinux")
    os_type                     = optional(string, "Linux")
    node_labels                 = optional(map(string), {})
    node_taints                 = optional(list(string), [])
    auto_scaling_enabled        = bool
    mode                        = optional(string, "User")
    zones                       = list(string)
    subnet_nodes_id             = optional(string, null)
    subnet_pods_id              = optional(string, null)
    temporary_name_for_rotation = optional(string, null)
    eviction_policy             = optional(string, "Delete")
    spot_max_price              = optional(number, -1)
    upgrade_settings = object({
      max_surge                     = string
      drain_timeout_in_minutes      = optional(number)
      node_soak_duration_in_minutes = optional(number)
      undrainable_node_behavior     = optional(string)
    })
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in var.spot_node_pool_settings :
      contains(["Deallocate", "Delete"], v.eviction_policy)
    ])
    error_message = "eviction_policy must be either 'Deallocate' or 'Delete'."
  }

  validation {
    condition = alltrue([
      for k, v in var.spot_node_pool_settings :
      v.upgrade_settings.undrainable_node_behavior == null || contains(["Cordon", "Schedule"], coalesce(v.upgrade_settings.undrainable_node_behavior, "null"))
    ])
    error_message = "spot_node_pool_settings.upgrade_settings.undrainable_node_behavior must be \"Cordon\", \"Schedule\", or null on every spot node pool."
  }
}

variable "kata_node_pool_settings" {
  description = <<-EOT
    Settings for Kata Containers node pools with hardware-isolated VM workload runtime.
    Kata Containers provide strong isolation by running each container in a lightweight
    VM, offering an additional security boundary between containers and the host.

    The following label and taint are automatically added to every Kata pool:
      - Label: workload-runtime=kata
      - Taint: workload-runtime=kata:NoSchedule

    Workloads must tolerate the taint to be scheduled on Kata nodes. Use a RuntimeClass
    with handler 'kata' for pods that should run in Kata containers:

      apiVersion: node.k8s.io/v1
      kind: RuntimeClass
      metadata:
        name: kata
      handler: kata
      scheduling:
        nodeSelector:
          workload-runtime: kata
        tolerations:
          - key: workload-runtime
            operator: Equal
            value: kata
            effect: NoSchedule

    Note: Kata node pools require VM sizes that support nested virtualization.
  EOT
  type = map(object({
    vm_size                     = string
    min_count                   = optional(number)
    max_count                   = optional(number)
    max_pods                    = optional(number)
    os_disk_size_gb             = number
    os_sku                      = optional(string, "AzureLinux")
    os_type                     = optional(string, "Linux")
    node_labels                 = optional(map(string), {})
    node_taints                 = optional(list(string), [])
    auto_scaling_enabled        = bool
    mode                        = optional(string, "User")
    zones                       = list(string)
    subnet_nodes_id             = optional(string, null)
    subnet_pods_id              = optional(string, null)
    temporary_name_for_rotation = optional(string, null)
    upgrade_settings = object({
      max_surge                     = string
      drain_timeout_in_minutes      = optional(number)
      node_soak_duration_in_minutes = optional(number)
      undrainable_node_behavior     = optional(string)
    })
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in var.kata_node_pool_settings :
      v.upgrade_settings.undrainable_node_behavior == null || contains(["Cordon", "Schedule"], coalesce(v.upgrade_settings.undrainable_node_behavior, "null"))
    ])
    error_message = "kata_node_pool_settings.upgrade_settings.undrainable_node_behavior must be \"Cordon\", \"Schedule\", or null on every kata node pool."
  }
}

variable "monitoring_account_name" {
  description = "The name of the monitoring account"
  default     = "MonitoringAccount1"
  type        = string
  validation {
    condition     = length(var.monitoring_account_name) > 0
    error_message = "The monitoring account name must not be empty."
  }
}

variable "azure_policy_enabled" {
  description = "Specifies whether Azure Policy is enabled for the Kubernetes Cluster."
  type        = bool
  default     = true
}

variable "local_account_disabled" {
  description = "Specifies whether the local account is disabled for the Kubernetes Cluster."
  type        = bool
  default     = true
}

variable "oidc_issuer_enabled" {
  description = "The OIDC issuer URL for the Kubernetes Cluster."
  type        = bool
  default     = true
}

variable "workload_identity_enabled" {
  description = "Specifies whether workload identity is enabled for the Kubernetes Cluster."
  type        = bool
  default     = true
}

variable "private_cluster_enabled" {
  description = "Specifies whether the Kubernetes Cluster is private."
  type        = bool
  default     = true
}

variable "cost_analysis_enabled" {
  description = "Specifies whether cost analysis is enabled for the Kubernetes Cluster."
  type        = bool
  default     = true
}

variable "private_cluster_public_fqdn_enabled" {
  description = "Specifies whether the private cluster has a public FQDN."
  type        = bool
  default     = true
}

variable "sku_tier" {
  description = "The SKU tier for the Kubernetes Cluster."
  type        = string
  default     = "Standard"
}

variable "private_dns_zone_id" {
  description = "The ID of the private DNS zone."
  type        = string
  default     = "None"
}

variable "automatic_upgrade_channel" {
  description = "The automatic upgrade channel for the Kubernetes Cluster."
  type        = string
  default     = "stable"
}

variable "service_cidr" {
  description = "The service CIDR for the Kubernetes Cluster."
  type        = string
  default     = "172.20.0.0/16"
}

variable "dns_service_ip" {
  description = "The DNS service IP for the Kubernetes Cluster."
  type        = string
  default     = "172.20.0.10"
}

variable "admin_group_object_ids" {
  description = "The object IDs of the admin groups for the Kubernetes Cluster."
  type        = list(string)
  default     = []
}

//If network_profile is not defined this might lead to unexpected aks behavior.

variable "network_profile" {
  description = <<-EOT
    Network profile configuration for the AKS cluster.

    outbound_type:
      - "loadBalancer" (default) - Requires exactly one of managed_outbound_ip_count,
        outbound_ip_address_ids, or outbound_ip_prefix_ids. These are mutually exclusive.
        outbound_ports_allocated sets SNAT ports per node (0-64000, multiple of 8; 0 is
        Azure automatic allocation; omit to leave the Azure default).
      - "userDefinedRouting" - Uses custom routing rules; no outbound IP configuration needed.
      - "userAssignedNATGateway" - Routes egress through a caller-managed NAT gateway
        associated with the node and pod subnets before cluster creation. Egress IPs and
        SNAT idle timeout (idle_timeout_in_minutes, 4-120, Azure default 4) are properties
        of the caller's azurerm_nat_gateway resource, not this module.

    pod_cidr: only for network_plugin_mode = "overlay". Null keeps the Azure default
      (10.244.0.0/16). It cannot be replaced after creation, and it must not overlap the
      VNet, the service CIDR or any directly connected network (peering, ExpressRoute, VPN).

    Cilium requirements:
      - network_data_plane = "cilium" requires network_plugin = "azure"
      - network_policy = "cilium" requires network_data_plane = "cilium"
      - advanced_networking_enabled requires network_data_plane = "cilium"
  EOT
  type = object({
    network_data_plane          = optional(string)
    network_plugin              = optional(string, "azure")
    network_plugin_mode         = optional(string, null)
    network_policy              = optional(string)
    pod_cidr                    = optional(string)
    service_cidr                = optional(string, "172.20.0.0/16")
    dns_service_ip              = optional(string, "172.20.0.10")
    outbound_type               = optional(string, "loadBalancer")
    managed_outbound_ip_count   = optional(number, null)
    outbound_ip_address_ids     = optional(list(string), null)
    outbound_ip_prefix_ids      = optional(list(string), null)
    idle_timeout_in_minutes     = optional(number, 30)
    outbound_ports_allocated    = optional(number, null)
    advanced_networking_enabled = optional(bool, false)
  })
  default = {
    network_plugin = "azure"
  }

  validation {
    condition = var.network_profile == null ? true : (
      (var.network_profile.managed_outbound_ip_count != null ? 1 : 0) +
      (var.network_profile.outbound_ip_address_ids != null ? 1 : 0) +
      (var.network_profile.outbound_ip_prefix_ids != null ? 1 : 0) <= 1
    )
    error_message = "Only one of managed_outbound_ip_count, outbound_ip_address_ids, or outbound_ip_prefix_ids can be specified in the network profile."
  }

  validation {
    condition = var.network_profile == null ? true : (
      var.network_profile.outbound_type != "loadBalancer" ||
      var.network_profile.managed_outbound_ip_count != null ||
      var.network_profile.outbound_ip_address_ids != null ||
      var.network_profile.outbound_ip_prefix_ids != null
    )
    error_message = "When outbound_type is 'loadBalancer', one of managed_outbound_ip_count, outbound_ip_address_ids, or outbound_ip_prefix_ids must be specified."
  }

  validation {
    condition = var.network_profile == null ? true : contains(
      ["loadBalancer", "userDefinedRouting", "userAssignedNATGateway"],
      var.network_profile.outbound_type
    )
    error_message = "network_profile.outbound_type must be loadBalancer, userDefinedRouting, or userAssignedNATGateway."
  }

  validation {
    condition = var.network_profile == null ? true : (
      var.network_profile.outbound_type != "userAssignedNATGateway" ||
      (
        var.network_profile.managed_outbound_ip_count == null &&
        var.network_profile.outbound_ip_address_ids == null &&
        var.network_profile.outbound_ip_prefix_ids == null &&
        var.network_profile.outbound_ports_allocated == null
      )
    )
    error_message = "When outbound_type is 'userAssignedNATGateway', managed_outbound_ip_count, outbound_ip_address_ids, outbound_ip_prefix_ids, and outbound_ports_allocated must not be set."
  }

  validation {
    condition = var.network_profile == null ? true : (
      var.network_profile.outbound_type == "loadBalancer" ||
      var.network_profile.outbound_ports_allocated == null
    )
    error_message = "outbound_ports_allocated is only valid when outbound_type is 'loadBalancer'."
  }

  validation {
    condition = var.network_profile == null ? true : (
      var.network_profile.outbound_ports_allocated == null ||
      (
        var.network_profile.outbound_ports_allocated >= 0 &&
        var.network_profile.outbound_ports_allocated <= 64000 &&
        (
          var.network_profile.outbound_ports_allocated == 0 ||
          var.network_profile.outbound_ports_allocated % 8 == 0
        )
      )
    )
    error_message = "outbound_ports_allocated must be between 0 and 64000 inclusive and a multiple of 8 (0 enables Azure automatic allocation)."
  }

  validation {
    condition = var.network_profile == null ? true : (
      var.network_profile.network_data_plane != "cilium" ||
      var.network_profile.network_plugin == "azure"
    )
    error_message = "When network_data_plane is set to 'cilium', network_plugin must be set to 'azure'."
  }
  validation {
    condition = var.network_profile == null ? true : (
      var.network_profile.network_policy != "azure" ||
      var.network_profile.network_plugin == "azure"
    )
    error_message = "When network_policy is set to 'azure', network_plugin must be set to 'azure'."
  }
  validation {
    condition = var.network_profile == null ? true : (
      var.network_profile.network_policy != "cilium" ||
      var.network_profile.network_data_plane == "cilium"
    )
    error_message = "When network_policy is set to 'cilium', network_data_plane must be set to 'cilium'."
  }
  validation {
    condition = var.network_profile == null ? true : (
      !var.network_profile.advanced_networking_enabled ||
      var.network_profile.network_data_plane == "cilium"
    )
    error_message = "When advanced_networking_enabled is set to true, network_data_plane must be set to 'cilium'."
  }
}

variable "defender_log_analytics_workspace_id" {
  description = "The ID of the Log Analytics Workspace for Microsoft Defender"
  type        = string
  default     = null
}

variable "maintenance_window_auto_upgrade" {
  description = "The maintenance window for automatic upgrades of the Kubernetes cluster."
  type = object({
    frequency    = optional(string, "Weekly")
    interval     = optional(number, 2)
    duration     = optional(number, 6)
    day_of_week  = optional(string, "Sunday")
    day_of_month = optional(number, null)
    week_index   = optional(string, null)
    start_time   = optional(string, "18:00")
    utc_offset   = optional(string, "+00:00")
    start_date   = optional(string, null)
    not_allowed = optional(list(object({
      start = string
      end   = string
    })), [])
  })
  default = null
  validation {
    condition     = var.maintenance_window_auto_upgrade == null ? true : contains(local.maintenance_window_validations.valid_frequencies, var.maintenance_window_auto_upgrade.frequency)
    error_message = "Frequency must be one of: Daily, Weekly, AbsoluteMonthly, RelativeMonthly"
  }

  validation {
    condition     = var.maintenance_window_auto_upgrade == null ? true : var.maintenance_window_auto_upgrade.interval > 0
    error_message = "Interval must be a positive number"
  }

  validation {
    condition     = var.maintenance_window_auto_upgrade == null ? true : var.maintenance_window_auto_upgrade.duration >= 4 && var.maintenance_window_auto_upgrade.duration <= 24
    error_message = "Duration must be between 4 and 24 hours"
  }

  validation {
    condition = var.maintenance_window_auto_upgrade == null ? true : (
      var.maintenance_window_auto_upgrade.frequency != "Weekly" ||
      contains(local.maintenance_window_validations.valid_days_of_week, var.maintenance_window_auto_upgrade.day_of_week)
    )
    error_message = "When frequency is Weekly, day_of_week must be one of: Monday, Tuesday, Wednesday, Thursday, Friday, Saturday, Sunday"
  }

  validation {
    condition = var.maintenance_window_auto_upgrade == null ? true : (
      var.maintenance_window_auto_upgrade.frequency != "AbsoluteMonthly" ||
      (
        var.maintenance_window_auto_upgrade.day_of_month == null ? false : (
          var.maintenance_window_auto_upgrade.day_of_month >= 0 &&
          var.maintenance_window_auto_upgrade.day_of_month <= 31
        )
      )
    )
    error_message = "When frequency is AbsoluteMonthly, day_of_month must be between 0 and 31"
  }

  validation {
    condition = var.maintenance_window_auto_upgrade == null ? true : (
      var.maintenance_window_auto_upgrade.frequency != "RelativeMonthly" ||
      (var.maintenance_window_auto_upgrade.week_index == null ? false : contains(local.maintenance_window_validations.valid_week_indexes, var.maintenance_window_auto_upgrade.week_index))
    )
    error_message = "When frequency is RelativeMonthly, week_index must be one of: First, Second, Third, Fourth, Last"
  }

  validation {
    condition = var.maintenance_window_auto_upgrade == null ? true : (
      var.maintenance_window_auto_upgrade.start_time != null ||
      can(regex(local.maintenance_window_validations.time_format_regex, var.maintenance_window_auto_upgrade.start_time))
    )
    error_message = "start_time must be in HH:mm format"
  }

  validation {
    condition = var.maintenance_window_auto_upgrade == null ? true : (
      var.maintenance_window_auto_upgrade.utc_offset != null ||
      can(regex(local.maintenance_window_validations.utc_offset_regex, var.maintenance_window_auto_upgrade.utc_offset))
    )
    error_message = "utc_offset must be in +/-HH:mm format"
  }
}

variable "maintenance_window_node_os" {
  description = "The maintenance window for node OS upgrades of the Kubernetes cluster."
  type = object({
    frequency    = optional(string, "Weekly")
    interval     = optional(number, 1)
    duration     = optional(number, 6)
    day_of_week  = optional(string, "Sunday")
    day_of_month = optional(number, null)
    week_index   = optional(string, null)
    start_time   = optional(string, "00:00")
    utc_offset   = optional(string, "+00:00")
    start_date   = optional(string, null)
    not_allowed = optional(list(object({
      start = string
      end   = string
    })), [])
  })
  default = null
  validation {
    condition     = var.maintenance_window_node_os == null ? true : contains(local.maintenance_window_validations.valid_frequencies, var.maintenance_window_node_os.frequency)
    error_message = "Frequency must be one of: Daily, Weekly, AbsoluteMonthly, RelativeMonthly"
  }

  validation {
    condition     = var.maintenance_window_node_os == null ? true : var.maintenance_window_node_os.interval > 0
    error_message = "Interval must be a positive number"
  }

  validation {
    condition     = var.maintenance_window_node_os == null ? true : var.maintenance_window_node_os.duration >= 4 && var.maintenance_window_node_os.duration <= 24
    error_message = "Duration must be between 4 and 24 hours"
  }

  validation {
    condition = var.maintenance_window_node_os == null ? true : (
      var.maintenance_window_node_os.frequency != "Weekly" ||
      contains(local.maintenance_window_validations.valid_days_of_week, var.maintenance_window_node_os.day_of_week)
    )
    error_message = "When frequency is Weekly, day_of_week must be one of: Monday, Tuesday, Wednesday, Thursday, Friday, Saturday, Sunday"
  }

  validation {
    condition = var.maintenance_window_node_os == null ? true : (
      var.maintenance_window_node_os.frequency != "AbsoluteMonthly" ||
      (
        var.maintenance_window_node_os.day_of_month == null ? false : (
          var.maintenance_window_node_os.day_of_month >= 0 &&
          var.maintenance_window_node_os.day_of_month <= 31
        )
      )
    )
    error_message = "When frequency is AbsoluteMonthly, day_of_month must be between 0 and 31"
  }

  validation {
    condition = var.maintenance_window_node_os == null ? true : (
      var.maintenance_window_node_os.frequency != "RelativeMonthly" ||
      (var.maintenance_window_node_os.week_index == null ? false : contains(local.maintenance_window_validations.valid_week_indexes, var.maintenance_window_node_os.week_index))
    )
    error_message = "When frequency is RelativeMonthly, week_index must be one of: First, Second, Third, Fourth, Last"
  }

  validation {
    condition = var.maintenance_window_node_os == null ? true : (
      var.maintenance_window_node_os.start_time != null ||
      can(regex(local.maintenance_window_validations.time_format_regex, var.maintenance_window_node_os.start_time))
    )
    error_message = "start_time must be in HH:mm format"
  }

  validation {
    condition = var.maintenance_window_node_os == null ? true : (
      var.maintenance_window_node_os.utc_offset != null ||
      can(regex(local.maintenance_window_validations.utc_offset_regex, var.maintenance_window_node_os.utc_offset))
    )
    error_message = "utc_offset must be in +/-HH:mm format"
  }
}

variable "node_os_upgrade_channel" {
  description = "The upgrade channel for the node OS image. Possible values are Unmanaged, SecurityPatch, NodeImage, None."
  type        = string
  default     = "NodeImage"

  validation {
    condition     = contains(["Unmanaged", "SecurityPatch", "NodeImage", "None"], var.node_os_upgrade_channel)
    error_message = "node_os_upgrade_channel must be one of: Unmanaged, SecurityPatch, NodeImage, None"
  }
}

variable "upgrade_override" {
  description = "Override settings for AKS cluster upgrades. Forces upgrades past safeguards. Once set, this block cannot be removed from the configuration. effective_until is required due to azurerm provider bug #28960."
  type = object({
    force_upgrade_enabled = bool
    effective_until       = string
  })
  default = null

  validation {
    condition = var.upgrade_override == null ? true : (
      can(regex("^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$", var.upgrade_override.effective_until))
    )
    error_message = "effective_until is required (azurerm provider bug #28960 sends empty string for null) and must be in RFC 3339 format (e.g. 2025-10-01T13:00:00Z)."
  }
}

variable "alert_configuration" {
  description = "Configuration for AKS alerts and monitoring"
  type = object({
    email_receiver = optional(object({
      email_address = string
      name          = optional(string, "aks-alerts-email")
    }), null)
    action_group = optional(object({
      short_name = optional(string, "aks-alerts")
      location   = optional(string, "germanywestcentral")
    }), null)
  })
  default = null
}

variable "alerts" {
  description = "Map of alerts to create for the AKS cluster. Supports both activity log alerts and metric alerts. Set to {} to disable all default alerts. The alert type is determined by which criteria block is specified (activity_log_criteria or metric_criteria)."
  type = map(object({
    name        = string
    description = optional(string, "")
    enabled     = optional(bool, true)

    # For metric alerts only
    severity    = optional(number, 3)
    frequency   = optional(string, "PT5M")
    window_size = optional(string, "PT15M")

    # Activity log alert criteria (mutually exclusive with metric_criteria)
    activity_log_criteria = optional(object({
      operation_name = string
      category       = string
      levels         = optional(list(string), ["Error"])
      statuses       = optional(list(string), ["Failed"])
    }))

    # Metric alert criteria (mutually exclusive with activity_log_criteria)
    metric_criteria = optional(object({
      metric_namespace       = optional(string, "Microsoft.ContainerService/managedClusters")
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

    actions = optional(list(object({
      action_group_id    = string
      webhook_properties = optional(map(string), {})
    })))
  }))
  default = {
    aks_agent_pool_write_error = {
      name        = "AKS Agent Pool Write Error"
      description = "Alerts when agent pool write operations fail"
      enabled     = true
      activity_log_criteria = {
        operation_name = "Microsoft.ContainerService/managedClusters/agentpools/write"
        category       = "Administrative"
        levels         = ["Error"]
        statuses       = ["Failed"]
      }
    }
  }

  validation {
    condition = alltrue([
      for k, v in var.alerts :
      (v.activity_log_criteria != null) != (v.metric_criteria != null)
    ])
    error_message = "Each alert must specify exactly one of activity_log_criteria or metric_criteria, not both or neither."
  }
}

variable "default_action_group_ids" {
  description = "List of action group IDs to use for alerts that don't have explicit actions defined. Required to receive alert notifications."
  type        = list(string)
  validation {
    condition     = var.default_action_group_ids == null || length(var.default_action_group_ids) > 0
    error_message = "At least one action group ID must be provided to receive alert notifications. If you don't want to use any action groups, set default_action_group_ids to null."
  }
}


variable "identity" {
  description = <<-EOT
    Control-plane identity of the cluster. The default keeps the system-assigned identity.

    Use type = "UserAssigned" with exactly one identity ID when the identity needs role
    assignments before the cluster exists, for example Network Contributor on a subnet or
    route table that another team owns (outbound_type = "userDefinedRouting") or
    Private DNS Zone Contributor on a bring-your-own private DNS zone. A system-assigned
    identity only exists once the cluster is created, so it cannot receive those roles in time.
    Changing the type on an existing cluster is done in place by Azure.
  EOT
  type = object({
    type         = optional(string, "SystemAssigned")
    identity_ids = optional(list(string), [])
  })
  default  = {}
  nullable = false

  validation {
    condition     = contains(["SystemAssigned", "UserAssigned"], var.identity.type)
    error_message = "identity.type must be SystemAssigned or UserAssigned."
  }

  validation {
    condition     = var.identity.type == "UserAssigned" ? length(var.identity.identity_ids) == 1 : length(var.identity.identity_ids) == 0
    error_message = "identity.identity_ids must hold exactly one ID when type is UserAssigned, and none when it is SystemAssigned."
  }
}

variable "kubelet_identity" {
  description = <<-EOT
    Bring-your-own kubelet identity (the identity nodes pull images with). Null lets AKS
    create one in the node resource group. Requires identity.type = "UserAssigned", and
    the control-plane identity needs Managed Identity Operator on this identity before
    the cluster is created. Changing it replaces the cluster.
  EOT
  type = object({
    client_id                 = string
    object_id                 = string
    user_assigned_identity_id = string
  })
  default = null

  validation {
    condition     = var.kubelet_identity == null || var.identity.type == "UserAssigned"
    error_message = "kubelet_identity requires identity.type = \"UserAssigned\"."
  }
}

variable "run_command_enabled" {
  description = "Whether the Run Command feature (az aks command invoke) is enabled on the cluster."
  type        = bool
  default     = true
}

variable "host_encryption_enabled" {
  description = "Whether encryption at host is enabled on all node pools (default, additional and Kata). The subscription feature Microsoft.Compute/EncryptionAtHost must be registered first. Changing it on an existing pool rotates the pool."
  type        = bool
  default     = false
}

variable "custom_ca_trust_certificates_base64" {
  description = "Base64-encoded PEM certificates of certificate authorities the nodes trust in addition to the system store (AKS Custom CA Trust), for example the internal CA of a private container registry. At most 10."
  type        = list(string)
  default     = null

  validation {
    condition     = var.custom_ca_trust_certificates_base64 == null ? true : length(var.custom_ca_trust_certificates_base64) <= 10
    error_message = "custom_ca_trust_certificates_base64 accepts at most 10 certificates."
  }
}
