# Azure Kubernetes Service

## Pre-requisites
- To deploy this module, you have at least the following permissions:
    + Reader of the subscription
    + Contributor of the resource group

## SKUs
The Azure portal is unreliable to list all available SKUS to choose from (especially matching the Availibility Zones).
```
az vm list-skus --location <region> --zone --output table
az vm list-skus --location switzerlandnorth --zone --output table
```
Listing the SKUs specifically gives you insights wether your planned SKU is available for each zone.

## Examples

The module includes several example configurations:

1. **Simple Example** (`./examples/simple/`): Basic AKS cluster with default settings
2. **Custom Node Pools Example** (`./examples/custom-pools/`): Advanced configuration with multiple node pools
3. **Node Auto-Provisioning Example** (`./examples/node-auto-provisioning/`): AKS node auto-provisioning configuration

To run an example:

1. Navigate to the example directory:
   ```bash
   cd modules/azure-kubernetes-service/examples/simple  # or another example directory
   ```

2. Initialize and apply:
   ```bash
   terraform init
   terraform plan
   terraform apply
   ```

3. When done:
   ```bash
   terraform destroy
   ```

Remember to update the following variables in the example:
- `resource_group_name`
- `tenant_id`
- `resource_group_location`
- `cluster_name`
- `node_rg_name`

## Node Pools

Regular and spot node pools are managed through separate variables (`node_pool_settings` and `spot_node_pool_settings`) and separate Terraform resources. This split exists because `priority` is a `ForceNew` attribute — changing a pool between `Regular` and `Spot` destroys and recreates it. Keeping them in distinct resource blocks prevents accidental destruction of regular pools and makes the spot-specific attributes (`eviction_policy`, `spot_max_price`) explicit rather than conditional.

The spot resource automatically injects the required `kubernetes.azure.com/scalesetpriority=spot` label and `NoSchedule` taint. See the `spot_node_pool_settings` variable description for scheduling examples and eviction policy details.

## Networking

See the `network_profile` variable description for configuration details, validation rules, and outbound traffic options.

```hcl
network_profile = {
  network_plugin = "azure"
  network_policy = "azure"
  service_cidr   = "172.20.0.0/16"
  dns_service_ip = "172.20.0.10"
  outbound_type  = "loadBalancer"

  # Outbound options (mutually exclusive)
  managed_outbound_ip_count = 1
  # outbound_ip_address_ids = ["/subscriptions/.../publicIPs/ip1"]
  # outbound_ip_prefix_ids  = ["/subscriptions/.../publicIPPrefixes/prefix1"]

  # SNAT ports per node (loadBalancer only; 0 = Azure auto; NAT gateway has no equivalent)
  # outbound_ports_allocated = 3000
}
```

### NAT gateway egress

Use `outbound_type = "userAssignedNATGateway"` to route cluster egress through a caller-managed NAT gateway. The module does not create the NAT gateway or subnet associations — provision those alongside your VNet before calling this module. SNAT idle timeout is configured on `azurerm_nat_gateway.idle_timeout_in_minutes` (4–120, Azure default 4), not on this module.

```hcl
resource "azurerm_nat_gateway" "egress" {
  name                    = "aks-egress"
  location                = var.location
  resource_group_name     = var.resource_group_name
  sku_name                = "Standard"
  idle_timeout_in_minutes = 30
}

resource "azurerm_public_ip" "egress" {
  name                = "aks-egress"
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_nat_gateway_public_ip_association" "egress" {
  nat_gateway_id       = azurerm_nat_gateway.egress.id
  public_ip_address_id = azurerm_public_ip.egress.id
}

resource "azurerm_subnet_nat_gateway_association" "nodes" {
  subnet_id      = azurerm_subnet.aks_nodes.id
  nat_gateway_id = azurerm_nat_gateway.egress.id
}

resource "azurerm_subnet_nat_gateway_association" "pods" {
  subnet_id      = azurerm_subnet.aks_pods.id
  nat_gateway_id = azurerm_nat_gateway.egress.id
}

module "aks" {
  source = "./modules/azure-kubernetes-service"

  network_profile = {
    outbound_type = "userAssignedNATGateway"
  }
}
```

Azure supports in-place migration from `loadBalancer` to `userAssignedNATGateway`, but the NAT gateway must be associated with the node and pod subnets before changing `outbound_type`.

## Alerts and Monitoring

The default `alerts` variable includes an activity log alert for agent pool write failures. Provide `default_action_group_ids` to receive notifications. Set `alerts = {}` to disable all defaults. See the `alerts` variable description for the full schema.

```hcl
module "aks" {
  source = "./modules/azure-kubernetes-service"

  default_action_group_ids = [azurerm_monitor_action_group.example.id]

  alerts = {
    high_node_cpu = {
      name     = "High Node CPU Usage"
      severity = 2
      metric_criteria = {
        metric_name = "node_cpu_usage_percentage"
        aggregation = "Average"
        operator    = "GreaterThan"
        threshold   = 80
      }
    }
  }
}
```

Prometheus-based alerts are available when `azure_prometheus_grafana_monitor` is enabled. See the [prometheus-alerts example](./examples/prometheus-alerts/) and [activity-log-alerts example](./examples/activity-log-alerts/).

## Logging

`log_analytics_workspace` is the shared sink. Two independent toggles control what is sent there:

| Variable | What it ships | Default |
|---|---|---|
| `control_plane_logs` | AKS resource diagnostic logs via Azure Monitor diagnostic settings — no agent | `enabled = true`, `categories = ["cluster-autoscaler", "karpenter-events"]` |
| `data_plane_logs` | Container Insights telemetry (container logs, perf counters, Cilium network flow logs) via the `oms_agent` add-on and a Data Collection Rule | `enabled = false` |

For a complete customized logging setup, including Azure-native data-plane logs and caller-managed Log Analytics tables, see [the logging example](./examples/logging-test/).

## Settings fixed at creation

Some settings can only be chosen when the cluster or a node pool is created. All of them default to `null`, which keeps the behaviour of earlier versions.

| Input | Scope | Changing it later |
|---|---|---|
| `disk_encryption_set_id` | cluster: OS disks of every node, node auto provisioning nodes included | replaces the cluster |
| `kubelet_identity` (needs `control_plane_identity.type = "UserAssigned"`) | cluster | replaces the cluster |
| `default_node_pool.max_pods`, `os_disk_type`, `host_encryption_enabled` | default pool | rebuilds the pool through `temporary_name_for_rotation` |
| `os_disk_type`, `host_encryption_enabled` in `node_pool_settings`, `spot_node_pool_settings`, `kata_node_pool_settings` | that pool | rebuilds the pool |

Prepare these before the cluster: the Disk Encryption Set with its key and roles, the kubelet identity with the Managed Identity Operator role for the control plane identity, and the `Microsoft.Compute/EncryptionAtHost` feature on the subscription.

Two settings have no azurerm field, so the module writes them through the Azure API (`azapi_update_resource`, AKS API `2026-01-01`) after the cluster and its pools exist:

- `local_dns_mode` on any pool sets the AKS LocalDNS profile (`Preferred`, `Required` or `Disabled`). When the value differs from the pool's current mode, AKS reimages the pool's nodes.
- `network_profile.advanced_networking_security` sets the ACNS policy level (`FQDN` or `L7`) and WireGuard transit encryption (on unless `transit_encryption_enabled = false`). It needs `advanced_networking_enabled = true`.

Removing either input later leaves the Azure setting as it is; set the value you want instead. The module therefore requires the `Azure/azapi` provider (`~> 2.14`); without a `provider "azapi"` block, Terraform configures it from the same `ARM_*` environment variables as azurerm.

## Migrating kata node pools from < 8.0.0

Before `8.0.0`, `kata_node_pool_settings` provisioned `azapi_resource.kata_node_pool`. `8.0.0` replaces it with native `azurerm_kubernetes_cluster_node_pool.kata_node_pool` (`workload_runtime = "KataVmIsolation"`), now that the azurerm provider supports it directly. Both resource types manage the same underlying Azure resource (`.../managedClusters/{cluster}/agentPools/{pool}`), so you can migrate in-place instead of destroying and recreating the pool.

If you have an existing kata node pool, add the following to your root module, replacing `<key>` with the key(s) used in your `kata_node_pool_settings` map (e.g. `module.aks.kubernetes_cluster_id` assumes your module instance is named `aks`):

```hcl
removed {
  from = module.aks.azapi_resource.kata_node_pool

  lifecycle {
    destroy = false
  }
}

import {
  to = module.aks.azurerm_kubernetes_cluster_node_pool.kata_node_pool["<key>"]
  id = "${module.aks.kubernetes_cluster_id}/agentPools/<key>"
}
```

Apply once with both blocks in place, then remove them in a follow-up commit — they're only needed for the one-time migration. If you skip this step, Terraform will try to create a duplicate agent pool and the apply will fail (loudly, not silently).

If you don't have an existing kata node pool, no action is needed.

# Module

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.12 |
| <a name="requirement_azapi"></a> [azapi](#requirement\_azapi) | ~> 2.14 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | ~> 5 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_azapi"></a> [azapi](#provider\_azapi) | ~> 2.14 |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | ~> 5 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [azapi_update_resource.advanced_networking_security](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/update_resource) | resource |
| [azapi_update_resource.node_pool_local_dns](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/update_resource) | resource |
| [azurerm_dashboard_grafana.grafana](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/dashboard_grafana) | resource |
| [azurerm_kubernetes_cluster.cluster](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/kubernetes_cluster) | resource |
| [azurerm_kubernetes_cluster_node_pool.kata_node_pool](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/kubernetes_cluster_node_pool) | resource |
| [azurerm_kubernetes_cluster_node_pool.node_pool](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/kubernetes_cluster_node_pool) | resource |
| [azurerm_kubernetes_cluster_node_pool.spot_node_pool](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/kubernetes_cluster_node_pool) | resource |
| [azurerm_monitor_action_group.aks_alerts](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_action_group) | resource |
| [azurerm_monitor_activity_log_alert.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_activity_log_alert) | resource |
| [azurerm_monitor_alert_prometheus_rule_group.cluster_level_alerts](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_alert_prometheus_rule_group) | resource |
| [azurerm_monitor_alert_prometheus_rule_group.kubernetes_recording_rules_rule_group](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_alert_prometheus_rule_group) | resource |
| [azurerm_monitor_alert_prometheus_rule_group.node_level_alerts](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_alert_prometheus_rule_group) | resource |
| [azurerm_monitor_alert_prometheus_rule_group.node_recording_rules_rule_group](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_alert_prometheus_rule_group) | resource |
| [azurerm_monitor_alert_prometheus_rule_group.pod_level_alerts](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_alert_prometheus_rule_group) | resource |
| [azurerm_monitor_alert_prometheus_rule_group.ux_recording_rules_rule_group](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_alert_prometheus_rule_group) | resource |
| [azurerm_monitor_data_collection_endpoint.monitor_dce](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_endpoint) | resource |
| [azurerm_monitor_data_collection_rule.ci_dcr](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_rule) | resource |
| [azurerm_monitor_data_collection_rule.monitor_dcr](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_rule) | resource |
| [azurerm_monitor_data_collection_rule_association.ci_dcr_asc](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_rule_association) | resource |
| [azurerm_monitor_data_collection_rule_association.monitor_dcr_asc](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_rule_association) | resource |
| [azurerm_monitor_diagnostic_setting.aks_diagnostic_logs](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_diagnostic_setting) | resource |
| [azurerm_monitor_metric_alert.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_metric_alert) | resource |
| [azurerm_monitor_workspace.monitor_workspace](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_workspace) | resource |
| [azurerm_monitor_diagnostic_categories.aks](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/monitor_diagnostic_categories) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_admin_group_object_ids"></a> [admin\_group\_object\_ids](#input\_admin\_group\_object\_ids) | The object IDs of the admin groups for the Kubernetes Cluster. | `list(string)` | `[]` | no |
| <a name="input_alert_configuration"></a> [alert\_configuration](#input\_alert\_configuration) | Configuration for AKS alerts and monitoring | <pre>object({<br/>    email_receiver = optional(object({<br/>      email_address = string<br/>      name          = optional(string, "aks-alerts-email")<br/>    }), null)<br/>    action_group = optional(object({<br/>      short_name = optional(string, "aks-alerts")<br/>      location   = optional(string, "germanywestcentral")<br/>    }), null)<br/>  })</pre> | `null` | no |
| <a name="input_alerts"></a> [alerts](#input\_alerts) | Map of alerts to create for the AKS cluster. Supports both activity log alerts and metric alerts. Set to {} to disable all default alerts. The alert type is determined by which criteria block is specified (activity\_log\_criteria or metric\_criteria). | <pre>map(object({<br/>    name        = string<br/>    description = optional(string, "")<br/>    enabled     = optional(bool, true)<br/><br/>    # For metric alerts only<br/>    severity    = optional(number, 3)<br/>    frequency   = optional(string, "PT5M")<br/>    window_size = optional(string, "PT15M")<br/><br/>    # Activity log alert criteria (mutually exclusive with metric_criteria)<br/>    activity_log_criteria = optional(object({<br/>      operation_name = string<br/>      category       = string<br/>      levels         = optional(list(string), ["Error"])<br/>      statuses       = optional(list(string), ["Failed"])<br/>    }))<br/><br/>    # Metric alert criteria (mutually exclusive with activity_log_criteria)<br/>    metric_criteria = optional(object({<br/>      metric_namespace       = optional(string, "Microsoft.ContainerService/managedClusters")<br/>      metric_name            = string<br/>      aggregation            = string<br/>      operator               = string<br/>      threshold              = number<br/>      skip_metric_validation = optional(bool, false)<br/>      dimension = optional(list(object({<br/>        name     = string<br/>        operator = string # Include, Exclude, StartsWith<br/>        values   = list(string)<br/>      })), [])<br/>    }))<br/><br/>    actions = optional(list(object({<br/>      action_group_id    = string<br/>      webhook_properties = optional(map(string), {})<br/>    })))<br/>  }))</pre> | <pre>{<br/>  "aks_agent_pool_write_error": {<br/>    "activity_log_criteria": {<br/>      "category": "Administrative",<br/>      "levels": [<br/>        "Error"<br/>      ],<br/>      "operation_name": "Microsoft.ContainerService/managedClusters/agentpools/write",<br/>      "statuses": [<br/>        "Failed"<br/>      ]<br/>    },<br/>    "description": "Alerts when agent pool write operations fail",<br/>    "enabled": true,<br/>    "name": "AKS Agent Pool Write Error"<br/>  }<br/>}</pre> | no |
| <a name="input_api_server_authorized_ip_ranges"></a> [api\_server\_authorized\_ip\_ranges](#input\_api\_server\_authorized\_ip\_ranges) | The IP ranges that are allowed to access the Kubernetes API server. | `list(string)` | `null` | no |
| <a name="input_application_gateway_id"></a> [application\_gateway\_id](#input\_application\_gateway\_id) | The ID of the Application Gateway. | `string` | `null` | no |
| <a name="input_automatic_upgrade_channel"></a> [automatic\_upgrade\_channel](#input\_automatic\_upgrade\_channel) | The automatic upgrade channel for the Kubernetes Cluster. | `string` | `"stable"` | no |
| <a name="input_azure_policy_enabled"></a> [azure\_policy\_enabled](#input\_azure\_policy\_enabled) | Specifies whether Azure Policy is enabled for the Kubernetes Cluster. | `bool` | `true` | no |
| <a name="input_azure_prometheus_grafana_monitor"></a> [azure\_prometheus\_grafana\_monitor](#input\_azure\_prometheus\_grafana\_monitor) | Specifies a Prometheus-Grafana add-on profile for the Kubernetes Cluster. | <pre>object({<br/>    enabled                = bool<br/>    azure_monitor_location = string<br/>    azure_monitor_rg_name  = string<br/>    grafana_major_version  = optional(number, 13)<br/>    identity = optional(object({<br/>      type         = string<br/>      identity_ids = optional(list(string))<br/>      }), {<br/>      type = "SystemAssigned"<br/>    })<br/>  })</pre> | <pre>{<br/>  "azure_monitor_location": "westeurope",<br/>  "azure_monitor_rg_name": "monitor-rg",<br/>  "enabled": false,<br/>  "grafana_major_version": 13,<br/>  "identity": {<br/>    "type": "SystemAssigned"<br/>  }<br/>}</pre> | no |
| <a name="input_cluster_name"></a> [cluster\_name](#input\_cluster\_name) | The name of the Kubernetes cluster. | `string` | n/a | yes |
| <a name="input_control_plane_identity"></a> [control\_plane\_identity](#input\_control\_plane\_identity) | Identity of the cluster control plane.<br/><br/>- "SystemAssigned" (default) - Azure creates the identity together with the cluster.<br/>- "UserAssigned" - Uses exactly the identities in identity\_ids. Create the identity and<br/>  grant it its network roles (for example on the node subnet) before the cluster, so<br/>  the cluster can be deleted and created again without losing those grants. | <pre>object({<br/>    type         = optional(string, "SystemAssigned")<br/>    identity_ids = optional(list(string), [])<br/>  })</pre> | `{}` | no |
| <a name="input_control_plane_logs"></a> [control\_plane\_logs](#input\_control\_plane\_logs) | AKS control-plane diagnostic logs streamed directly from Azure Monitor diagnostic settings<br/>into log\_analytics\_workspace. No agent required. Defaults to cluster-autoscaler and<br/>karpenter-events. Has no effect when log\_analytics\_workspace is null.<br/>See https://learn.microsoft.com/en-gb/azure/aks/monitor-aks-reference#resource-logs | <pre>object({<br/>    enabled    = optional(bool, true)<br/>    categories = optional(list(string), ["cluster-autoscaler", "karpenter-events"])<br/>  })</pre> | `{}` | no |
| <a name="input_cost_analysis_enabled"></a> [cost\_analysis\_enabled](#input\_cost\_analysis\_enabled) | Specifies whether cost analysis is enabled for the Kubernetes Cluster. | `bool` | `true` | no |
| <a name="input_data_plane_logs"></a> [data\_plane\_logs](#input\_data\_plane\_logs) | AKS data-plane telemetry via the Container Insights add-on (the oms\_agent AKS profile)<br/>and a dedicated Data Collection Rule. Covers container logs and/or Cilium network flow<br/>logs depending on `streams`. Only needed for clusters without a self-hosted<br/>observability stack (Loki/Alloy/Tailscale) already covering this signal. Defaults to<br/>disabled. Has no effect when log\_analytics\_workspace is null. | <pre>object({<br/>    enabled = optional(bool, false)<br/>    streams = optional(list(string), ["Microsoft-ContainerInsights-Group-Default"])<br/>  })</pre> | `{}` | no |
| <a name="input_default_action_group_ids"></a> [default\_action\_group\_ids](#input\_default\_action\_group\_ids) | List of action group IDs to use for alerts that don't have explicit actions defined. Required to receive alert notifications. | `list(string)` | n/a | yes |
| <a name="input_default_node_pool"></a> [default\_node\_pool](#input\_default\_node\_pool) | Default system node pool configuration.<br/><br/>The following settings are fixed when the pool is created; changing them later rebuilds the<br/>pool through temporary\_name\_for\_rotation. Leave them null to keep the provider and Azure<br/>defaults.<br/>  - max\_pods: maximum pods per node (30 to 250 for a system pool).<br/>  - os\_disk\_type: "Managed" (Azure default) or "Ephemeral". An ephemeral OS disk needs a VM<br/>    size whose cache, temporary or NVMe disk holds os\_disk\_size\_gb.<br/>  - host\_encryption\_enabled: encryption at host. The subscription must have the feature<br/>    Microsoft.Compute/EncryptionAtHost registered.<br/><br/>local\_dns\_mode sets the AKS LocalDNS profile of the pool ("Preferred", "Required" or<br/>"Disabled") through the Azure API, because azurerm has no field for it. AKS applies it after<br/>the pool exists; when it differs from the pool's current mode, AKS reimages the nodes. Leave it<br/>null to keep the AKS default. Removing it later does not revert the mode in Azure. | <pre>object({<br/>    vm_size                     = optional(string, "Standard_D2s_v5")<br/>    node_count                  = optional(number)<br/>    min_count                   = optional(number)<br/>    max_count                   = optional(number)<br/>    max_pods                    = optional(number)<br/>    os_disk_size_gb             = optional(number, 100)<br/>    os_disk_type                = optional(string)<br/>    os_sku                      = optional(string)<br/>    host_encryption_enabled     = optional(bool)<br/>    local_dns_mode              = optional(string)<br/>    zones                       = optional(list(string), ["1", "3"])<br/>    temporary_name_for_rotation = optional(string, "defaultrepl")<br/>  })</pre> | <pre>{<br/>  "max_count": 5,<br/>  "min_count": 2<br/>}</pre> | no |
| <a name="input_default_subnet_nodes_id"></a> [default\_subnet\_nodes\_id](#input\_default\_subnet\_nodes\_id) | The ID of the subnet for nodes. Primarily used for the default node pool. For additional node pools, supply subnet settings in the node\_pool\_settings for more granular control. | `string` | n/a | yes |
| <a name="input_default_subnet_pods_id"></a> [default\_subnet\_pods\_id](#input\_default\_subnet\_pods\_id) | The ID of the subnet for pods. Primarily used for the default node pool. If not provided, the node subnet will be used for pods. While this can be null for backwards compatibility, segregating pods and nodes into separate subnets is recommended for production environments. For additional node pools, supply subnet settings in the node\_pool\_settings for more granular control. | `string` | `null` | no |
| <a name="input_defender_log_analytics_workspace_id"></a> [defender\_log\_analytics\_workspace\_id](#input\_defender\_log\_analytics\_workspace\_id) | The ID of the Log Analytics Workspace for Microsoft Defender | `string` | `null` | no |
| <a name="input_disk_encryption_set_id"></a> [disk\_encryption\_set\_id](#input\_disk\_encryption\_set\_id) | ID of the Disk Encryption Set that encrypts the OS disks of all nodes with a customer-managed key, node auto provisioning nodes included. It can only be set when the cluster is created: changing it later replaces the cluster. The cluster identity needs read access to the Disk Encryption Set, and the Disk Encryption Set identity needs access to its key, before the cluster is created. Leave it null to keep platform-managed keys. | `string` | `null` | no |
| <a name="input_dns_service_ip"></a> [dns\_service\_ip](#input\_dns\_service\_ip) | The DNS service IP for the Kubernetes Cluster. | `string` | `"172.20.0.10"` | no |
| <a name="input_drain_timeout_in_minutes"></a> [drain\_timeout\_in\_minutes](#input\_drain\_timeout\_in\_minutes) | Maximum minutes AKS will wait for pods on a node to drain during an upgrade. AKS uses a short internal default (~6 min) which is too tight for slow-to-evict workloads (Kata-VM, large stateful pods, custom controllers). Range 0-1440. | `number` | `null` | no |
| <a name="input_grafana_name"></a> [grafana\_name](#input\_grafana\_name) | The name of the managed Grafana instance. When null, the name is the first 15 characters of cluster\_name followed by -grafana, which is not unique for cluster names that only differ after the 15th character. | `string` | `null` | no |
| <a name="input_kata_node_pool_settings"></a> [kata\_node\_pool\_settings](#input\_kata\_node\_pool\_settings) | Settings for Kata Containers node pools with hardware-isolated VM workload runtime.<br/>Kata Containers provide strong isolation by running each container in a lightweight<br/>VM, offering an additional security boundary between containers and the host.<br/><br/>The following label and taint are automatically added to every Kata pool:<br/>  - Label: workload-runtime=kata<br/>  - Taint: workload-runtime=kata:NoSchedule<br/><br/>Workloads must tolerate the taint to be scheduled on Kata nodes. Use a RuntimeClass<br/>with handler 'kata' for pods that should run in Kata containers:<br/><br/>  apiVersion: node.k8s.io/v1<br/>  kind: RuntimeClass<br/>  metadata:<br/>    name: kata<br/>  handler: kata<br/>  scheduling:<br/>    nodeSelector:<br/>      workload-runtime: kata<br/>    tolerations:<br/>      - key: workload-runtime<br/>        operator: Equal<br/>        value: kata<br/>        effect: NoSchedule<br/><br/>Note: Kata node pools require VM sizes that support nested virtualization.<br/><br/>os\_disk\_type, host\_encryption\_enabled and local\_dns\_mode work as described for<br/>default\_node\_pool; leave them null to keep the provider and Azure defaults. | <pre>map(object({<br/>    vm_size                     = string<br/>    min_count                   = optional(number)<br/>    max_count                   = optional(number)<br/>    node_count                  = optional(number)<br/>    max_pods                    = optional(number)<br/>    os_disk_size_gb             = number<br/>    os_disk_type                = optional(string)<br/>    host_encryption_enabled     = optional(bool)<br/>    local_dns_mode              = optional(string)<br/>    os_sku                      = optional(string, "AzureLinux")<br/>    os_type                     = optional(string, "Linux")<br/>    node_labels                 = optional(map(string), {})<br/>    node_taints                 = optional(list(string), [])<br/>    auto_scaling_enabled        = bool<br/>    mode                        = optional(string, "User")<br/>    zones                       = list(string)<br/>    subnet_nodes_id             = optional(string, null)<br/>    subnet_pods_id              = optional(string, null)<br/>    temporary_name_for_rotation = optional(string, null)<br/>    upgrade_settings = object({<br/>      max_surge                     = string<br/>      drain_timeout_in_minutes      = optional(number)<br/>      node_soak_duration_in_minutes = optional(number)<br/>      undrainable_node_behavior     = optional(string)<br/>    })<br/>  }))</pre> | `{}` | no |
| <a name="input_kubelet_identity"></a> [kubelet\_identity](#input\_kubelet\_identity) | User-assigned identity for the kubelet on every node, created before the cluster. Leave it<br/>null to let AKS create the kubelet identity in the node resource group.<br/><br/>Requires control\_plane\_identity.type = "UserAssigned", and the control plane identity needs<br/>the Managed Identity Operator role on this identity before the cluster is created. The<br/>kubelet identity is fixed when the cluster is created: changing it later replaces the<br/>cluster. | <pre>object({<br/>    client_id                 = string<br/>    object_id                 = string<br/>    user_assigned_identity_id = string<br/>  })</pre> | `null` | no |
| <a name="input_kubernetes_version"></a> [kubernetes\_version](#input\_kubernetes\_version) | The Kubernetes version to use for the AKS cluster. If not specified (null), the latest stable version will be used and version changes will be ignored. If specified, version changes will be tracked. | `string` | `null` | no |
| <a name="input_local_account_disabled"></a> [local\_account\_disabled](#input\_local\_account\_disabled) | Specifies whether the local account is disabled for the Kubernetes Cluster. | `bool` | `true` | no |
| <a name="input_log_analytics_workspace"></a> [log\_analytics\_workspace](#input\_log\_analytics\_workspace) | The Log Analytics Workspace configuration for monitoring and logging. | <pre>object({<br/>    id                  = string<br/>    location            = string<br/>    resource_group_name = string<br/>  })</pre> | `null` | no |
| <a name="input_maintenance_window_auto_upgrade"></a> [maintenance\_window\_auto\_upgrade](#input\_maintenance\_window\_auto\_upgrade) | The maintenance window for automatic upgrades of the Kubernetes cluster. | <pre>object({<br/>    frequency    = optional(string, "Weekly")<br/>    interval     = optional(number, 2)<br/>    duration     = optional(number, 6)<br/>    day_of_week  = optional(string, "Sunday")<br/>    day_of_month = optional(number, null)<br/>    week_index   = optional(string, null)<br/>    start_time   = optional(string, "18:00")<br/>    utc_offset   = optional(string, "+00:00")<br/>    start_date   = optional(string, null)<br/>    not_allowed = optional(list(object({<br/>      start = string<br/>      end   = string<br/>    })), [])<br/>  })</pre> | `null` | no |
| <a name="input_maintenance_window_day"></a> [maintenance\_window\_day](#input\_maintenance\_window\_day) | The day of the maintenance window. | `string` | `"Sunday"` | no |
| <a name="input_maintenance_window_end"></a> [maintenance\_window\_end](#input\_maintenance\_window\_end) | The end hour of the maintenance window. | `number` | `23` | no |
| <a name="input_maintenance_window_node_os"></a> [maintenance\_window\_node\_os](#input\_maintenance\_window\_node\_os) | The maintenance window for node OS upgrades of the Kubernetes cluster. | <pre>object({<br/>    frequency    = optional(string, "Weekly")<br/>    interval     = optional(number, 1)<br/>    duration     = optional(number, 6)<br/>    day_of_week  = optional(string, "Sunday")<br/>    day_of_month = optional(number, null)<br/>    week_index   = optional(string, null)<br/>    start_time   = optional(string, "00:00")<br/>    utc_offset   = optional(string, "+00:00")<br/>    start_date   = optional(string, null)<br/>    not_allowed = optional(list(object({<br/>      start = string<br/>      end   = string<br/>    })), [])<br/>  })</pre> | `null` | no |
| <a name="input_maintenance_window_start"></a> [maintenance\_window\_start](#input\_maintenance\_window\_start) | The start hour of the maintenance window. | `number` | `16` | no |
| <a name="input_max_surge"></a> [max\_surge](#input\_max\_surge) | The maximum number of nodes to surge during upgrades. | `number` | `1` | no |
| <a name="input_monitoring_account_name"></a> [monitoring\_account\_name](#input\_monitoring\_account\_name) | The name of the monitoring account | `string` | `"MonitoringAccount1"` | no |
| <a name="input_network_profile"></a> [network\_profile](#input\_network\_profile) | Network profile configuration for the AKS cluster.<br/><br/>outbound\_type:<br/>  - "loadBalancer" (default) - Requires exactly one of managed\_outbound\_ip\_count,<br/>    outbound\_ip\_address\_ids, or outbound\_ip\_prefix\_ids. These are mutually exclusive.<br/>    outbound\_ports\_allocated sets SNAT ports per node (0-64000, multiple of 8; 0 is<br/>    Azure automatic allocation; omit to leave the Azure default).<br/>  - "userDefinedRouting" - Uses custom routing rules; no outbound IP configuration needed.<br/>  - "userAssignedNATGateway" - Routes egress through a caller-managed NAT gateway<br/>    associated with the node and pod subnets before cluster creation. Egress IPs and<br/>    SNAT idle timeout (idle\_timeout\_in\_minutes, 4-120, Azure default 4) are properties<br/>    of the caller's azurerm\_nat\_gateway resource, not this module.<br/><br/>pod\_cidr:<br/>  - Overlay pod range. Only valid with network\_plugin\_mode = "overlay"; leave null to keep<br/>    the Azure default (10.244.0.0/16). Use distinct ranges when several clusters share<br/>    peered networks.<br/><br/>advanced\_networking\_security:<br/>  - Advanced Container Networking Services security settings that azurerm cannot set,<br/>    written through the Azure API after the cluster exists. Requires<br/>    advanced\_networking\_enabled = true. Leave it null to keep the Azure defaults.<br/>  - advanced\_network\_policies: "FQDN" or "L7".<br/>  - transit\_encryption\_enabled: encrypt pod traffic between nodes with WireGuard (default<br/>    true); false writes "None". Changing it on a running cluster restarts Cilium on all nodes.<br/>  - Removing the whole object later does not revert the settings in Azure.<br/><br/>Cilium requirements:<br/>  - network\_data\_plane = "cilium" requires network\_plugin = "azure"<br/>  - network\_policy = "cilium" requires network\_data\_plane = "cilium"<br/>  - advanced\_networking\_enabled requires network\_data\_plane = "cilium" | <pre>object({<br/>    network_data_plane          = optional(string)<br/>    network_plugin              = optional(string, "azure")<br/>    network_plugin_mode         = optional(string, null)<br/>    network_policy              = optional(string)<br/>    pod_cidr                    = optional(string, null)<br/>    service_cidr                = optional(string, "172.20.0.0/16")<br/>    dns_service_ip              = optional(string, "172.20.0.10")<br/>    outbound_type               = optional(string, "loadBalancer")<br/>    managed_outbound_ip_count   = optional(number, null)<br/>    outbound_ip_address_ids     = optional(list(string), null)<br/>    outbound_ip_prefix_ids      = optional(list(string), null)<br/>    idle_timeout_in_minutes     = optional(number, 30)<br/>    outbound_ports_allocated    = optional(number, null)<br/>    advanced_networking_enabled = optional(bool, false)<br/>    advanced_networking_security = optional(object({<br/>      advanced_network_policies  = string<br/>      transit_encryption_enabled = optional(bool, true)<br/>    }))<br/>  })</pre> | <pre>{<br/>  "network_plugin": "azure"<br/>}</pre> | no |
| <a name="input_node_autoscaling"></a> [node\_autoscaling](#input\_node\_autoscaling) | Cluster node autoscaling mode. Use cluster-autoscaler for managed node pool autoscaling, node-auto-provisioning for AKS NAP, or none for fixed pools only. | <pre>object({<br/>    mode = optional(string, "cluster-autoscaler")<br/>    node_auto_provisioning = optional(object({<br/>      default_node_pools = optional(string, "None")<br/>    }), {})<br/>    profile = optional(object({<br/>      max_graceful_termination_sec     = optional(number, 14400)<br/>      skip_nodes_with_local_storage    = optional(bool, false)<br/>      expander                         = optional(string, "least-waste")<br/>      scale_down_unneeded              = optional(string, "10m")<br/>      scale_down_delay_after_delete    = optional(string, "120s")<br/>      scale_down_utilization_threshold = optional(number, 0.6)<br/>    }), {})<br/>  })</pre> | <pre>{<br/>  "mode": "cluster-autoscaler"<br/>}</pre> | no |
| <a name="input_node_os_upgrade_channel"></a> [node\_os\_upgrade\_channel](#input\_node\_os\_upgrade\_channel) | The upgrade channel for the node OS image. Possible values are Unmanaged, SecurityPatch, NodeImage, None. | `string` | `"NodeImage"` | no |
| <a name="input_node_pool_settings"></a> [node\_pool\_settings](#input\_node\_pool\_settings) | The settings for the node pools. Note that if you specify a subnet\_pods\_id for one of the node pools, you must specify it for all node pools. node\_count is the fixed node count of a pool without auto scaling (for example next to node auto provisioning); leave it null to keep the provider default. os\_disk\_type (Managed or Ephemeral), host\_encryption\_enabled and local\_dns\_mode (Preferred, Required or Disabled) work as described for default\_node\_pool; leave them null to keep the provider and Azure defaults. | <pre>map(object({<br/>    vm_size                     = string<br/>    min_count                   = optional(number)<br/>    max_count                   = optional(number)<br/>    node_count                  = optional(number)<br/>    max_pods                    = optional(number)<br/>    os_disk_size_gb             = number<br/>    os_disk_type                = optional(string)<br/>    host_encryption_enabled     = optional(bool)<br/>    local_dns_mode              = optional(string)<br/>    os_sku                      = optional(string, "AzureLinux")<br/>    os_type                     = optional(string, "Linux")<br/>    node_labels                 = map(string)<br/>    node_taints                 = list(string)<br/>    auto_scaling_enabled        = bool<br/>    mode                        = string<br/>    zones                       = list(string)<br/>    subnet_nodes_id             = optional(string, null)<br/>    subnet_pods_id              = optional(string, null)<br/>    temporary_name_for_rotation = optional(string, null)<br/>    upgrade_settings = object({<br/>      max_surge                     = string<br/>      drain_timeout_in_minutes      = optional(number)<br/>      node_soak_duration_in_minutes = optional(number)<br/>      undrainable_node_behavior     = optional(string)<br/>    })<br/>  }))</pre> | `{}` | no |
| <a name="input_node_rg_name"></a> [node\_rg\_name](#input\_node\_rg\_name) | The name of the node resource group for the AKS cluster. | `string` | n/a | yes |
| <a name="input_node_soak_duration_in_minutes"></a> [node\_soak\_duration\_in\_minutes](#input\_node\_soak\_duration\_in\_minutes) | Time AKS waits after a new node becomes Ready before moving on to the next node during an upgrade. Range 0-30. | `number` | `null` | no |
| <a name="input_oidc_issuer_enabled"></a> [oidc\_issuer\_enabled](#input\_oidc\_issuer\_enabled) | The OIDC issuer URL for the Kubernetes Cluster. | `bool` | `true` | no |
| <a name="input_private_cluster_enabled"></a> [private\_cluster\_enabled](#input\_private\_cluster\_enabled) | Specifies whether the Kubernetes Cluster is private. | `bool` | `true` | no |
| <a name="input_private_cluster_public_fqdn_enabled"></a> [private\_cluster\_public\_fqdn\_enabled](#input\_private\_cluster\_public\_fqdn\_enabled) | Specifies whether the private cluster has a public FQDN. | `bool` | `true` | no |
| <a name="input_private_dns_zone_id"></a> [private\_dns\_zone\_id](#input\_private\_dns\_zone\_id) | The ID of the private DNS zone. | `string` | `"None"` | no |
| <a name="input_prometheus_cluster_alert_rules"></a> [prometheus\_cluster\_alert\_rules](#input\_prometheus\_cluster\_alert\_rules) | Cluster level alert rules for Prometheus monitoring | <pre>list(object({<br/>    action = optional(object({<br/>      action_group_id = string<br/>    }))<br/>    alert       = optional(string)<br/>    annotations = optional(map(string))<br/>    enabled     = optional(bool)<br/>    expression  = string<br/>    for         = optional(string)<br/>    labels      = optional(map(string))<br/>    record      = optional(string)<br/>    alert_resolution = optional(object({<br/>      auto_resolved   = bool<br/>      time_to_resolve = string<br/>    }))<br/>    severity = optional(number)<br/>  }))</pre> | `null` | no |
| <a name="input_prometheus_kubernetes_recording_rules"></a> [prometheus\_kubernetes\_recording\_rules](#input\_prometheus\_kubernetes\_recording\_rules) | Kubernetes level recording rules for Prometheus monitoring | <pre>list(object({<br/>    enabled    = optional(bool, true)<br/>    record     = string<br/>    expression = string<br/>    labels     = optional(map(string))<br/>  }))</pre> | `null` | no |
| <a name="input_prometheus_node_alert_rules"></a> [prometheus\_node\_alert\_rules](#input\_prometheus\_node\_alert\_rules) | Node level alert rules for Prometheus monitoring | <pre>list(object({<br/>    action = optional(object({<br/>      action_group_id = string<br/>    }))<br/>    alert       = optional(string)<br/>    annotations = optional(map(string))<br/>    enabled     = optional(bool)<br/>    expression  = string<br/>    for         = optional(string)<br/>    labels      = optional(map(string))<br/>    record      = optional(string)<br/>    alert_resolution = optional(object({<br/>      auto_resolved   = bool<br/>      time_to_resolve = string<br/>    }))<br/>    severity = optional(number)<br/>  }))</pre> | `null` | no |
| <a name="input_prometheus_node_recording_rules"></a> [prometheus\_node\_recording\_rules](#input\_prometheus\_node\_recording\_rules) | Node level recording rules for Prometheus monitoring | <pre>list(object({<br/>    enabled    = optional(bool, true)<br/>    record     = string<br/>    expression = string<br/>    labels     = optional(map(string))<br/>  }))</pre> | `null` | no |
| <a name="input_prometheus_pod_alert_rules"></a> [prometheus\_pod\_alert\_rules](#input\_prometheus\_pod\_alert\_rules) | Pod level alert rules for Prometheus monitoring | <pre>list(object({<br/>    action = optional(object({<br/>      action_group_id = string<br/>    }))<br/>    alert       = optional(string)<br/>    annotations = optional(map(string))<br/>    enabled     = optional(bool)<br/>    expression  = string<br/>    for         = optional(string)<br/>    labels      = optional(map(string))<br/>    record      = optional(string)<br/>    alert_resolution = optional(object({<br/>      auto_resolved   = bool<br/>      time_to_resolve = string<br/>    }))<br/>    severity = optional(number)<br/>  }))</pre> | `null` | no |
| <a name="input_prometheus_ux_recording_rules"></a> [prometheus\_ux\_recording\_rules](#input\_prometheus\_ux\_recording\_rules) | UX level recording rules for Prometheus monitoring | <pre>list(object({<br/>    enabled    = optional(bool, true)<br/>    record     = string<br/>    expression = string<br/>    labels     = optional(map(string))<br/>  }))</pre> | `null` | no |
| <a name="input_resource_group_location"></a> [resource\_group\_location](#input\_resource\_group\_location) | The location of the resource group. | `string` | n/a | yes |
| <a name="input_resource_group_name"></a> [resource\_group\_name](#input\_resource\_group\_name) | The name of the resource group. | `string` | n/a | yes |
| <a name="input_segregated_node_and_pod_subnets_enabled"></a> [segregated\_node\_and\_pod\_subnets\_enabled](#input\_segregated\_node\_and\_pod\_subnets\_enabled) | Some legacy or smaller clusters might not want to split nodes and pods into different subnets. Falsifying this will force the module to only use 1 subnet for both nodes and pods. It is not recommended for production use cases. | `bool` | `true` | no |
| <a name="input_service_cidr"></a> [service\_cidr](#input\_service\_cidr) | The service CIDR for the Kubernetes Cluster. | `string` | `"172.20.0.0/16"` | no |
| <a name="input_sku_tier"></a> [sku\_tier](#input\_sku\_tier) | The SKU tier for the Kubernetes Cluster. | `string` | `"Standard"` | no |
| <a name="input_spot_node_pool_settings"></a> [spot\_node\_pool\_settings](#input\_spot\_node\_pool\_settings) | Settings for spot instance node pools. Spot VMs offer unused Azure capacity at<br/>significant discounts but can be evicted at any time when Azure needs the capacity back.<br/><br/>The following label and taint are automatically added to every spot pool:<br/>  - Label: kubernetes.azure.com/scalesetpriority=spot<br/>  - Taint: kubernetes.azure.com/scalesetpriority=spot:NoSchedule<br/><br/>Workloads must tolerate the taint to be scheduled on spot nodes. To prefer spot<br/>but fall back to regular nodes, use a preferredDuringScheduling node affinity:<br/><br/>  affinity:<br/>    nodeAffinity:<br/>      preferredDuringSchedulingIgnoredDuringExecution:<br/>        - weight: 100<br/>          preference:<br/>            matchExpressions:<br/>              - key: kubernetes.azure.com/scalesetpriority<br/>                operator: In<br/>                values:<br/>                  - spot<br/>  tolerations:<br/>    - key: kubernetes.azure.com/scalesetpriority<br/>      operator: Equal<br/>      value: spot<br/>      effect: NoSchedule<br/><br/>eviction\_policy:<br/>  - "Delete"      (default) - VM and its OS disk are deleted on eviction.<br/>                    Nodes scale back via the autoscaler when capacity returns.<br/>  - "Deallocate"  - VM is stopped and deallocated, keeping the OS disk.<br/>                    Allows faster restart but incurs storage costs for the disk.<br/><br/>spot\_max\_price:<br/>  - -1            (default) - Caps at the current on-demand price for the VM SKU.<br/>                    The VM is only evicted for capacity reasons, never for price.<br/>  - positive value - Hard USD-per-hour ceiling (up to 5 decimal places).<br/>                    The VM is evicted when the spot price exceeds this value.<br/><br/>Spot pools can only run in "User" mode (not "System") and should not host<br/>workloads that cannot tolerate interruptions (e.g. stateful services without<br/>checkpointing, single-replica controllers).<br/><br/>os\_disk\_type, host\_encryption\_enabled and local\_dns\_mode work as described for<br/>default\_node\_pool; leave them null to keep the provider and Azure defaults. | <pre>map(object({<br/>    vm_size                     = string<br/>    min_count                   = optional(number)<br/>    max_count                   = optional(number)<br/>    max_pods                    = optional(number)<br/>    os_disk_size_gb             = number<br/>    os_disk_type                = optional(string)<br/>    host_encryption_enabled     = optional(bool)<br/>    local_dns_mode              = optional(string)<br/>    os_sku                      = optional(string, "AzureLinux")<br/>    os_type                     = optional(string, "Linux")<br/>    node_labels                 = optional(map(string), {})<br/>    node_taints                 = optional(list(string), [])<br/>    auto_scaling_enabled        = bool<br/>    mode                        = optional(string, "User")<br/>    zones                       = list(string)<br/>    subnet_nodes_id             = optional(string, null)<br/>    subnet_pods_id              = optional(string, null)<br/>    temporary_name_for_rotation = optional(string, null)<br/>    eviction_policy             = optional(string, "Delete")<br/>    spot_max_price              = optional(number, -1)<br/>    upgrade_settings = object({<br/>      max_surge                     = string<br/>      drain_timeout_in_minutes      = optional(number)<br/>      node_soak_duration_in_minutes = optional(number)<br/>      undrainable_node_behavior     = optional(string)<br/>    })<br/>  }))</pre> | `{}` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags to apply to resources. | `map(string)` | `{}` | no |
| <a name="input_tenant_id"></a> [tenant\_id](#input\_tenant\_id) | The tenant ID for the Azure subscription. | `string` | n/a | yes |
| <a name="input_undrainable_node_behavior"></a> [undrainable\_node\_behavior](#input\_undrainable\_node\_behavior) | What AKS does when a node can't be drained within the timeout (default\_node\_pool only). "Schedule" (AKS default) fails the upgrade. "Cordon" leaves the node cordoned and continues so one stuck workload doesn't block the whole upgrade. Set per-pool via *\_node\_pool\_settings.upgrade\_settings.undrainable\_node\_behavior for user pools. | `string` | `null` | no |
| <a name="input_upgrade_override"></a> [upgrade\_override](#input\_upgrade\_override) | Override settings for AKS cluster upgrades. Forces upgrades past safeguards. Once set, this block cannot be removed from the configuration. effective\_until is required due to azurerm provider bug #28960. | <pre>object({<br/>    force_upgrade_enabled = bool<br/>    effective_until       = string<br/>  })</pre> | `null` | no |
| <a name="input_workload_identity_enabled"></a> [workload\_identity\_enabled](#input\_workload\_identity\_enabled) | Specifies whether workload identity is enabled for the Kubernetes Cluster. | `bool` | `true` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_agic_identity_client_id"></a> [agic\_identity\_client\_id](#output\_agic\_identity\_client\_id) | The client ID of the identity used by the Application Gateway Ingress Controller. |
| <a name="output_agic_identity_object_id"></a> [agic\_identity\_object\_id](#output\_agic\_identity\_object\_id) | The object ID of the identity used by the Application Gateway Ingress Controller. |
| <a name="output_cluster_resource"></a> [cluster\_resource](#output\_cluster\_resource) | The properties of the Kubernetes cluster. |
| <a name="output_csi_identity_client_id"></a> [csi\_identity\_client\_id](#output\_csi\_identity\_client\_id) | The client ID of the identity used by the CSI driver. |
| <a name="output_csi_identity_object_id"></a> [csi\_identity\_object\_id](#output\_csi\_identity\_object\_id) | The object ID of the identity used by the CSI driver. |
| <a name="output_csi_user_assigned_identity_name"></a> [csi\_user\_assigned\_identity\_name](#output\_csi\_user\_assigned\_identity\_name) | The name of the user-assigned identity for the CSI driver. Prefer using the csi\_identity\_client\_id and csi\_identity\_object\_id outputs as they are more reliable. |
| <a name="output_grafana_identity_principal_id"></a> [grafana\_identity\_principal\_id](#output\_grafana\_identity\_principal\_id) | The principal ID of the Grafana identity. |
| <a name="output_kubernetes_cluster_id"></a> [kubernetes\_cluster\_id](#output\_kubernetes\_cluster\_id) | The ID of the Kubernetes cluster. |
| <a name="output_kubernetes_node_rg_name"></a> [kubernetes\_node\_rg\_name](#output\_kubernetes\_node\_rg\_name) | The name of the node resource group. This name is important as the CSI driver identity is created there. |
| <a name="output_kublet_identity_client_id"></a> [kublet\_identity\_client\_id](#output\_kublet\_identity\_client\_id) | The client ID of the identity used by the kubelet. |
| <a name="output_kublet_identity_object_id"></a> [kublet\_identity\_object\_id](#output\_kublet\_identity\_object\_id) | The object ID of the identity used by the kubelet. |
| <a name="output_node_autoscaling"></a> [node\_autoscaling](#output\_node\_autoscaling) | Configured cluster node autoscaling mode. |
<!-- END_TF_DOCS -->

## Upgrading

### ~> `7.0.0`

Version 7.0.0 replaces the flat AKS logging variables with two object variables that split control-plane diagnostics from Container Insights data-plane telemetry. It also stops managing Log Analytics workspace tables; manage table plan and retention in the caller when needed.

#### Removed variables

- `diagnostic_logs_categories`
- `container_insights_streams`
- `container_insights_enabled`
- `basic_log_tables`
- `log_table_plan`
- `retention_in_days`

#### Variable mapping

| Before (6.x) | After (7.0.0) |
|---|---|
| `diagnostic_logs_categories = ["cluster-autoscaler"]` | `control_plane_logs = { categories = ["cluster-autoscaler"] }` |
| `diagnostic_logs_categories = null` (all categories) | `control_plane_logs = { categories = ["cloud-controller-manager", "cluster-autoscaler", "csi-azuredisk-controller", "csi-azurefile-controller", "csi-snapshot-controller", "kube-audit-admin", "kube-scheduler"] }` |
| `container_insights_streams = ["Microsoft-ContainerNetworkLogs"]` | `data_plane_logs = { enabled = true, streams = ["Microsoft-ContainerNetworkLogs"] }` |
| *(implicit: CI always on when LAW set)* | `data_plane_logs = { enabled = true }` to preserve previous behaviour |
| `container_insights_enabled = false` | `data_plane_logs = {}` (default: `enabled = false`) |
| `basic_log_tables`, `log_table_plan`, `retention_in_days` | Manage `azurerm_log_analytics_workspace_table` resources outside this module |

> [!IMPORTANT]
> Container Insights is **off by default** in 7.0.0. If you currently pass `container_insights_streams` (or rely on the implicit default stream), you **must** set `data_plane_logs = { enabled = true, streams = [...] }` or data-plane ingestion will stop after upgrade. Control-plane diagnostics now default to `cluster-autoscaler` only; pass all previous categories explicitly if you need to preserve the old default.

> [!NOTE]
> Carrying logging settings over 1:1 preserves the AKS diagnostic setting, Container Insights add-on, and data collection rule. `azurerm_log_analytics_workspace_table.basic_log_table` resources are removed from the module and should be imported or recreated in caller-owned Terraform if you still want Terraform to manage table plans or retention.

See [the logging example](./examples/logging-test/) for a 7.0.0 configuration with customized control-plane logs, Azure-native data-plane logs, and caller-managed Log Analytics tables.

### ~> `6.0.0`

Version 6.0.0 replaces the separate default node pool variables with a single `default_node_pool` object and adds explicit cluster node autoscaling modes.

#### Default Node Pool Changes

The following variables have been removed:

- `kubernetes_default_node_size`
- `kubernetes_default_node_count_min`
- `kubernetes_default_node_count_max`
- `kubernetes_default_node_os_disk_size`
- `kubernetes_default_node_zones`

Move their values into `default_node_pool`:

```hcl
# Before (5.x)
kubernetes_default_node_size         = "Standard_D2s_v5"
kubernetes_default_node_count_min    = 2
kubernetes_default_node_count_max    = 5
kubernetes_default_node_os_disk_size = 100
kubernetes_default_node_zones        = ["1", "3"]

# After (6.0.0)
default_node_pool = {
  vm_size         = "Standard_D2s_v5"
  min_count       = 2
  max_count       = 5
  os_disk_size_gb = 100
  zones           = ["1", "3"]
}
```

#### Node Autoscaling Modes

Cluster Autoscaler remains the default:

```hcl
node_autoscaling = {
  mode = "cluster-autoscaler"
}
```

To use AKS node auto-provisioning, set `mode = "node-auto-provisioning"`, set a fixed `default_node_pool.node_count`, and disable per-pool autoscaling on all regular, spot, and Kata node pools:

```hcl
node_autoscaling = {
  mode = "node-auto-provisioning"
  node_auto_provisioning = {
    default_node_pools = "None"
  }
}

default_node_pool = {
  node_count = 2
}
```

#### Explicit User Node Pools

`node_pool_settings` now defaults to `{}`. Earlier versions created implicit `stable` and `burst` user pools when callers omitted this variable. To keep those pools during the 6.0.0 upgrade, copy them into the caller configuration before upgrading:

```hcl
node_pool_settings = {
  stable = {
    vm_size         = "Standard_D8s_v5"
    min_count       = 2
    max_count       = 10
    os_disk_size_gb = 100
    os_sku          = "AzureLinux"
    node_labels = {
      pool = "stable"
    }
    node_taints                 = []
    auto_scaling_enabled        = true
    mode                        = "User"
    zones                       = ["1", "3"]
    temporary_name_for_rotation = "stablerepl"
    upgrade_settings = {
      max_surge = "10%"
    }
  }
  burst = {
    vm_size         = "Standard_D8s_v5"
    min_count       = 0
    max_count       = 10
    os_disk_size_gb = 100
    os_sku          = "AzureLinux"
    node_labels = {
      pool = "burst"
    }
    node_taints                 = ["burst=true:NoSchedule"]
    auto_scaling_enabled        = true
    mode                        = "User"
    zones                       = ["1", "3"]
    temporary_name_for_rotation = "burstrepl"
    upgrade_settings = {
      max_surge = "10%"
    }
  }
}
```

### ~> `5.0.0`

The `default_action_group_ids` variable now requires explicit configuration:

```hcl
# Before - empty list was accepted
default_action_group_ids = []

# After - must provide action groups OR explicitly set to null
default_action_group_ids = [azurerm_monitor_action_group.example.id]  # Option 1: Enable alerts
default_action_group_ids = null                                        # Option 2: Disable alerts
```
### ~> `4.0.0`

Version 4.0.0 introduces several breaking changes to improve network configuration flexibility, monitoring capabilities, and simplify node pool management:

#### Network Profile Changes

1. **Network Policy Default Removed**: The `network_policy` property no longer defaults to "azure". You must explicitly set it if needed:

   ```hcl
   # Before (3.2.0)
   network_profile = {
     idle_timeout_in_minutes = 100
     outbound_ip_address_ids = ["ip-id-1", "ip-id-2"]
     # network_policy defaulted to "azure"
   }

   # After (4.0.0)
   network_profile = {
     idle_timeout_in_minutes = 100
     network_policy = "azure"  # Must be explicitly set
     outbound_ip_address_ids = ["ip-id-1", "ip-id-2"]
   }
   ```

   This change enables support for [Bring your own Container Network Interface (CNI) plugin with Azure Kubernetes Service (AKS)](https://learn.microsoft.com/en-us/azure/aks/use-byo-cni?tabs=azure-cli):

   ```hcl
   network_profile = {
     network_plugin = "none"  # BYO CNI
     outbound_ip_address_ids = ["ip-id-1", "ip-id-2"]
   }
   ```

2. **Network Data Plane Support**: Added support for `network_data_plane` configuration:

   ```hcl
   network_profile = {
     network_plugin     = "azure"
     network_data_plane = "cilium"  # New option
     network_policy     = "cilium"
   }
   ```

#### Log Analytics Workspace Changes

The `log_analytics_workspace_id` variable has been replaced with a more flexible `log_analytics_workspace` object:

```hcl
# Before (3.2.0)
log_analytics_workspace_id = "/subscriptions/.../resourceGroups/.../providers/Microsoft.OperationalInsights/workspaces/my-workspace"

# After (4.0.0)
log_analytics_workspace = {
  id                  = "/subscriptions/.../resourceGroups/.../providers/Microsoft.OperationalInsights/workspaces/my-workspace"
  location            = "westeurope"
  resource_group_name = "monitoring-rg"
}
```

Note: The new variable is optional/nullable, allowing for configurations without log analytics.

#### Node Pool Settings Changes

The unused `node_count` variable has been removed from `node_pool_settings`:

```hcl
# Before (3.2.0)
node_pool_settings = {
  stable = {
    node_count           = 1  # This was not used
    auto_scaling_enabled = true
    vm_size              = "Standard_D2s_v6"
    min_count            = 2
    max_count            = 5
    # ... other settings
  }
}

# After (4.0.0)
node_pool_settings = {
  stable = {
    auto_scaling_enabled = true
    vm_size              = "Standard_D2s_v6"
    min_count            = 2
    max_count            = 5
    # ... other settings
  }
}
```

#### Prometheus Alert Rules Changes

Prometheus alert rule variables now default to `null` instead of pre-configured rules:

```hcl
# Before (3.2.0) - extensive default alert rules were provided
# No configuration needed for basic alerts

# After (4.0.0) - must explicitly configure if needed
prometheus_node_alert_rules = [
  {
    alert      = "KubeNodeUnreachable"
    enabled    = true
    expression = "..."
    # ... configure your specific alert rules
  }
]

prometheus_cluster_alert_rules = [
  # ... configure your cluster-level alerts
]

prometheus_pod_alert_rules = [
  # ... configure your pod-level alerts
]
```

#### Azure Prometheus Grafana Monitor Changes

1. **Grafana Version**: Default major version changed from 10 to 11
2. **Identity Configuration**: Added identity configuration options

```hcl
# Before (3.2.0)
azure_prometheus_grafana_monitor = {
  enabled               = true
  grafana_major_version = 10  # Default was 10
  # ... other settings
}

# After (4.0.0)
azure_prometheus_grafana_monitor = {
  enabled               = true
  grafana_major_version = 11  # Default is now 11
  identity = {
    type = "SystemAssigned"  # New identity configuration
  }
  # ... other settings
}
```

#### Alert Configuration (New Feature)

Version 4.0.0 introduces optional alert configuration:

```hcl
alert_configuration = {
  email_receiver = {
    email_address = "alerts@example.com"
    name         = "aks-alerts-email"
  }
  action_group = {
    short_name = "aks-alerts"
    location   = "germanywestcentral"
  }
}
```

#### Migration Steps

1. **Update Network Profile**: Explicitly set `network_policy` if you were relying on the default "azure" value

2. **Replace Log Analytics Configuration**: Convert `log_analytics_workspace_id` to the new object format

3. **Remove node_count**: Remove the `node_count` field from your `node_pool_settings`

4. **Configure Prometheus Alerts**: If you were using the default alert rules, you'll need to explicitly configure them or set them to `null`

5. **Update Grafana Version**: If you need Grafana v10, explicitly set `grafana_major_version = 10`

6. **Review Resource Naming**: Monitor-related resources have updated naming patterns, which may affect existing deployments

#### Example Migration

```hcl
# Before (3.2.0)
module "aks" {
  source = "path/to/azure-kubernetes-service"
  
  log_analytics_workspace_id = "/subscriptions/.../workspaces/my-workspace"
  
  network_profile = {
    outbound_ip_address_ids = [azurerm_public_ip.example.id]
    # network_policy defaulted to "azure"
  }
  
  node_pool_settings = {
    stable = {
      node_count           = 1
      auto_scaling_enabled = true
      vm_size              = "Standard_D2s_v6"
      min_count            = 2
      max_count            = 5
    }
  }
  
  azure_prometheus_grafana_monitor = {
    enabled = true
    # grafana_major_version defaulted to 10
  }
}

# After (4.0.0)
module "aks" {
  source = "path/to/azure-kubernetes-service"
  
  log_analytics_workspace = {
    id                  = "/subscriptions/.../workspaces/my-workspace"
    location            = "westeurope"
    resource_group_name = "monitoring-rg"
  }
  
  network_profile = {
    network_policy          = "azure"  # Must be explicit
    outbound_ip_address_ids = [azurerm_public_ip.example.id]
  }
  
  node_pool_settings = {
    stable = {
      # node_count removed
      auto_scaling_enabled = true
      vm_size              = "Standard_D2s_v6"
      min_count            = 2
      max_count            = 5
    }
  }
  
  azure_prometheus_grafana_monitor = {
    enabled               = true
    grafana_major_version = 10  # Explicit if you need v10
    identity = {
      type = "SystemAssigned"
    }
  }
  
  # Configure alerts explicitly if needed
  prometheus_node_alert_rules    = null
  prometheus_cluster_alert_rules = null
  prometheus_pod_alert_rules     = null
}
```

### ~> `3.0.0`

Version 3.0.0 introduces several breaking changes to improve subnet configuration flexibility and network profile management:

#### Subnet Configuration Changes

1. The `subnet_nodes_id` variable has been replaced with `default_subnet_nodes_id`:
   ```hcl
   # Before
   subnet_nodes_id = "subnet-id"

   # After
   default_subnet_nodes_id = "subnet-id"
   ```

2. Added support for pod subnet separation with new variables:
   ```hcl
   default_subnet_pods_id = "pod-subnet-id"  # Optional, recommended for production
   segregated_node_and_pod_subnets_enabled = true  # Set to false to use single subnet for nodes and pods
   ```

3. Node pools can now specify their own subnet configurations:
   ```hcl
   node_pool_settings = {
     pool1 = {
       # ... existing settings ...
       subnet_nodes_id = "custom-node-subnet-id"  # Optional
       subnet_pods_id  = "custom-pod-subnet-id"   # Optional
     }
   }
   ```

#### Network Profile Changes

1. The `outbound_ip_address_ids` variable has been removed and replaced with a comprehensive `network_profile` variable:
   ```hcl
   # Before
   outbound_ip_address_ids = ["ip-id-1", "ip-id-2"]

   # After
   network_profile = {
     outbound_type           = "loadBalancer"
     outbound_ip_address_ids = ["ip-id-1", "ip-id-2"]
     network_plugin = "azure"
     network_policy = "azure"
     service_cidr   = "172.20.0.0/16"
     dns_service_ip = "172.20.0.10"
   }
   ```

2. The network profile now supports multiple outbound configurations:
   - `managed_outbound_ip_count`
   - `outbound_ip_address_ids`
   - `outbound_ip_prefix_ids`

   Note: These options are mutually exclusive, and one must be specified when using `outbound_type = "loadBalancer"`.

#### Migration Steps

1. Replace `subnet_nodes_id` with `default_subnet_nodes_id`

2. Pod subnet separation:

   **Option 1 - Pod subnet separation (recommended):**
   - Use separate subnets for pods and nodes
   - Add `default_subnet_pods_id`
   - Ensure `segregated_node_and_pod_subnets_enabled = true` (this is the default value)
   - Update node pool configurations to use the new subnet variables:
     ```hcl
     node_pool_settings = {
       pool1 = {
         # ... other settings ...
         subnet_nodes_id = "custom-node-subnet-id"  # Optional
         subnet_pods_id  = "custom-pod-subnet-id"   # Optional
       }
     }
     ```

   **Option 2 - No pod subnet separation:**
   - Have pods use the same subnet as nodes
   - Set `segregated_node_and_pod_subnets_enabled = false`

4. Replace `outbound_ip_address_ids` with the new `network_profile` configuration

