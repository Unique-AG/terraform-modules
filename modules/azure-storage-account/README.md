# Azure Storage Account

<!-- https://mermaid.live/ -->
```mermaid
---
title: azure-storage-account
config:
    layout: elk
---
graph TD
    subgraph perimeter
        K[Key] -->|provisioned in| KV[Key Vault]
        RA[Role Assignment] <-->|binds| UAMI[User-Assigned Managed Identity]
        RA -->|"Key: Get,Unwrap,Wrap"| KV
        SANR[Storage Account Network Rules]
        SMP["Storage Management Policy (advanced)"]
    end
    subgraph workloads
        subgraph module["azure-storage-account"]
            SA[Storage Account]
            CMK[Customer-Managed Key]
            CMK[Customer-Managed Key]
            SA -->|uses| CMK
        end
    end
    module -.->|"{storage_account_id}"| SANR
    module -.->|"{storage_account_id}"| SMP
    perimeter -->|"{key_vault_key_id,<br/>identity_id}"| module
    CMK -->|accesses using User-Assigned Managed Identity| K
```

You can learn in the [Design principles](../../DESIGN.md) about the `perimeter` and `workloads` as well as other design principles.

## Pre-requisites
- To deploy this module, you have at least the following permissions:
    + Reader of the subscription
    + Access to the [Key Vault key used for customer-managed encryption](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_account_customer_managed_key) when CMK is enabled
    + Contributor of the resource group
- Read [Blob Storage feature support in Azure Storage accounts](https://learn.microsoft.com/en-us/azure/storage/blobs/storage-feature-support-in-storage-accounts) to understand which combinations of values make sense and are supported

## Use Cases Unique AI

You can find basic examples in the [examples](./examples) folder. As this module is mostly used to deploy Unique AI, some specific configurations might be required per use case. Unique on purpose does not offer a selected module per use case as of today as keeping 4 modules (or 4 wrapper modules) updated is more error-prone and a configuration and management hell.

### Unique AI Ingestion Storage

The most relevant use case and straight forward. You can use the [`secure_by_default`](./examples/secure_by_default/main.tf) variant to start.

### Unique AI Ingestion Cache Store

The cache stores files temporarily until shortly after they are ingested. You can use the [`secure_by_default`](./examples/secure_by_default/main.tf) variant to start but then adjust the `storage_management_policy_default` to your `cache` time preferences, namely the `blob_to_deleted_after_last_modified_days`.

### Audit Log Storage

Clients wishing to store Unique Audit Logs can refer to the [`audit_logs`](./examples/audit_logs/main.tf) example. The key difference is the `is_nfs_mountable` flag and the specific storage time of 5 years (change that to whatever your compliance policies dictate).

> [!WARNING]
> Audit Logs can grow quite quickly, so will the costs. You might want to adjust the `account_replication_type` and adjust the `storage_management_policy_default` `*archive*` properties to move audit logs into an `archived` state reducing the costs.

### Write-once containers

Set `immutability` on a container to keep its blobs write-once for `period_in_days` ([Azure docs](https://learn.microsoft.com/azure/storage/blobs/immutable-time-based-retention-policy-overview)), see the [`write_once`](./examples/write_once/main.tf) example.

- Set `point_in_time_restore_days = -1`: point-in-time restore does not work with write-once blobs.
- Lock (`locked = true`) only after the policy is tested. A locked policy cannot be removed. azurerm up to 5.16 also refuses to extend a locked period ([provider bug](https://github.com/hashicorp/terraform-provider-azurerm/blob/v5.16.0/internal/services/storage/resources/storage_container_immutability_policy/r_schema.go#L81-L84)), so plan the period before locking.

### Observability Artefacts

As of today mostly used internally at Unique AI, this [`example`](./examples/observability_logs/main.tf) acts as storage for [Loki and Tempo](https://grafana.com/go/webinar/getting-started-with-grafana-lgtm-stack/). These workloads support workload identity access and thus the configuration differs from our normal config <!-- Unique internal fix ref to support identities as well: UN-14227 -->.

## Backups

This module supports creates Azure Data Protection Backup Vault for the storage account as well as backup configurations.

> [!NOTE]
> When using the module multiple times, each instance will automatically create a backup vault with a unique name by appending a random suffix to the base name. This ensures no naming conflicts occur between different module instances.

### Not supported for all configurations

Terraform validations ensure that only when backups are supported they will be created.

### 🛑 Automated tear-down blocked

The automatic creation of backup vaults leads to a dead-lock when the module shall be deprovisioned with terraform. Terraform can not self-destruct this module due to the protection of the backups. Use appropriate RBAC and human permissions to delete the instance, the policy and the vault if needed. It goes without saying, this destroys backups 🤨

## Networking

True to the [Design principles](../../DESIGN.md), Network limitations should not be done inside the module. That is why the module does not contain any networking limitations. The consumer should apply the network limitations in the `perimeter` layer, e.g. by using [`azurerm_storage_account_network_rules`](https://registry.terraform.io/providers/hashicorp/azurerm/3.117.0/docs/resources/storage_account_network_rules). The `storage_account_id` can be used to apply the network limitations.

⚠️ When using `is_nfs_mountable` then a `network_rules` variable is required as Azure does not allow the creation of such accounts without `Deny`ing traffic from creation.

## Change Feed Behavior

By default, change feed remains enabled through `data_protection_settings.change_feed_retention_days = 7` for backward compatibility.
Change feed is enabled only when `change_feed_enabled = true` and `change_feed_retention_days > 0`.

To disable change feed explicitly without changing retention defaults:

```hcl
data_protection_settings = {
  change_feed_enabled = false
}
```

# Module

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.5 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | ~> 5.5 |
| <a name="requirement_random"></a> [random](#requirement\_random) | ~> 3 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | ~> 5.5 |
| <a name="provider_random"></a> [random](#provider\_random) | ~> 3 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [azurerm_data_protection_backup_instance_blob_storage.backup_instance](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/data_protection_backup_instance_blob_storage) | resource |
| [azurerm_data_protection_backup_policy_blob_storage.backup_policy](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/data_protection_backup_policy_blob_storage) | resource |
| [azurerm_data_protection_backup_vault.backup_vault](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/data_protection_backup_vault) | resource |
| [azurerm_key_vault_key.storage-account-byok](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_key) | resource |
| [azurerm_key_vault_secret.storage-account-connection-string-1](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_secret) | resource |
| [azurerm_key_vault_secret.storage-account-connection-string-2](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_secret) | resource |
| [azurerm_private_endpoint.storage_account_pe_map](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint) | resource |
| [azurerm_role_assignment.backup_vault_storage_access](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_storage_account.storage_account](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_account) | resource |
| [azurerm_storage_account_customer_managed_key.cmk](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_account_customer_managed_key) | resource |
| [azurerm_storage_account_customer_managed_key.storage_account_cmk](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_account_customer_managed_key) | resource |
| [azurerm_storage_container.container](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_container) | resource |
| [azurerm_storage_container_immutability_policy.container](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_container_immutability_policy) | resource |
| [azurerm_storage_management_policy.default](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_management_policy) | resource |
| [random_string.suffix](https://registry.terraform.io/providers/hashicorp/random/latest/docs/resources/string) | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_access_tier"></a> [access\_tier](#input\_access\_tier) | Type of replication to use for this storage account. Learn more about storage account access tiers in the Azure Docs. Defaults to Cool as the difference is negligible for most use cases but is more cost-efficient. | `string` | `"Cool"` | no |
| <a name="input_account_kind"></a> [account\_kind](#input\_account\_kind) | Kind to use for the storage account. Learn more about storage account kinds in the Azure Docs. | `string` | `"StorageV2"` | no |
| <a name="input_account_replication_type"></a> [account\_replication\_type](#input\_account\_replication\_type) | Type of replication to use for this storage account. Learn more about storage account replication types in the Azure Docs. | `string` | `"ZRS"` | no |
| <a name="input_account_tier"></a> [account\_tier](#input\_account\_tier) | Tier to use for the storage account. Learn more about storage account tiers in the Azure Docs. | `string` | `"Standard"` | no |
| <a name="input_backup_instance"></a> [backup\_instance](#input\_backup\_instance) | Configuration for the backup instance when backup\_vault is enabled. | <pre>object({<br/>    name                            = optional(string, "default-blob-backup-instance")<br/>    storage_account_container_names = optional(list(string))<br/>    tags                            = optional(map(string), {})<br/>  })</pre> | <pre>{<br/>  "name": "default-blob-backup-instance",<br/>  "tags": {}<br/>}</pre> | no |
| <a name="input_backup_policy"></a> [backup\_policy](#input\_backup\_policy) | Configuration for the backup policy when backup\_vault is enabled. | <pre>object({<br/>    name                                   = optional(string, "default-blob-backup-policy")<br/>    operational_default_retention_duration = optional(string, "P2W")<br/>    vault_default_retention_duration       = optional(string)<br/>    backup_repeating_time_intervals        = optional(list(string), null)<br/>    time_zone                              = optional(string)<br/>    retention_rules = optional(list(object({<br/>      name     = string<br/>      priority = number<br/>      criteria = object({<br/>        absolute_criteria      = optional(string)<br/>        days_of_month          = optional(list(number))<br/>        days_of_week           = optional(list(string))<br/>        months_of_year         = optional(list(string))<br/>        scheduled_backup_times = optional(list(string))<br/>        weeks_of_month         = optional(list(string))<br/>      })<br/>      life_cycle = object({<br/>        data_store_type = optional(string, "VaultStore")<br/>        duration        = string<br/>      })<br/>    })), [])<br/>    tags = optional(map(string), {})<br/>  })</pre> | `{}` | no |
| <a name="input_backup_role_assignment_enabled"></a> [backup\_role\_assignment\_enabled](#input\_backup\_role\_assignment\_enabled) | Whether to create the role assignment for the backup vault to access the storage account. Set to false if you don't have permissions to create role assignments. | `bool` | `true` | no |
| <a name="input_backup_vault"></a> [backup\_vault](#input\_backup\_vault) | Configuration for Azure Data Protection Backup Vault. If provided, creates a backup vault and configures backup for the storage account. | <pre>object({<br/>    name                         = optional(string, "storage-backup-vault")<br/>    location                     = optional(string)<br/>    resource_group_name          = optional(string)<br/>    datastore_type               = optional(string, "VaultStore")<br/>    redundancy                   = optional(string, "ZoneRedundant")<br/>    cross_region_restore_enabled = optional(bool, false)<br/>    identity = optional(object({<br/>      type = string<br/>    }), { type = "SystemAssigned" })<br/>    retention_duration_in_days = optional(number, 14)<br/>    immutability               = optional(string, "Disabled")<br/>    soft_delete                = optional(string, "On")<br/>    tags                       = optional(map(string), {})<br/>    random_suffix_enabled      = optional(bool, true)<br/>  })</pre> | <pre>{<br/>  "name": "storage-backup-vault"<br/>}</pre> | no |
| <a name="input_connection_settings"></a> [connection\_settings](#input\_connection\_settings) | Object containing the connection strings and the Key Vault secret ID where the connection strings will be stored. Requires shared\_access\_key\_enabled to be true. | <pre>object({<br/>    connection_string_1 = string<br/>    connection_string_2 = string<br/>    key_vault_id        = string<br/>    expiration_date     = optional(string, "2099-12-31T23:59:59Z")<br/>  })</pre> | `null` | no |
| <a name="input_containers"></a> [containers](#input\_containers) | Map of containers to create in the storage account where the key is the name. `immutability` makes a container write-once for `period_in_days`, see Write-once containers in the README. | <pre>map(object({<br/>    access_type = optional(string, "private")<br/>    immutability = optional(object({<br/>      period_in_days = number<br/>      locked         = optional(bool, false)<br/>    }))<br/>  }))</pre> | `{}` | no |
| <a name="input_cors_rules"></a> [cors\_rules](#input\_cors\_rules) | CORS rules for the storage account | <pre>list(object({<br/>    allowed_origins    = list(string)<br/>    allowed_methods    = list(string)<br/>    allowed_headers    = list(string)<br/>    exposed_headers    = list(string)<br/>    max_age_in_seconds = number<br/>  }))</pre> | `[]` | no |
| <a name="input_customer_managed_key"></a> [customer\_managed\_key](#input\_customer\_managed\_key) | Customer-managed key for the storage account via azurerm\_storage\_account\_customer\_managed\_key. `key_vault_key_id` is the full Azure resource ID of the Key Vault key. The user-assigned identity must have access to unwrap that key. Set `federated_identity_client_id` for cross-tenant customer-managed keys. Callers should prefer versionless key ids (.versionless\_id instead of .id). | <pre>object({<br/>    key_vault_key_id             = string<br/>    user_assigned_identity_id    = string<br/>    federated_identity_client_id = optional(string, null)<br/>  })</pre> | `null` | no |
| <a name="input_data_protection_settings"></a> [data\_protection\_settings](#input\_data\_protection\_settings) | Settings for data protection features including soft delete, versioning, change feed and point-in-time restore. | <pre>object({<br/>    blob_soft_delete_retention_days      = optional(number, 30) # 1-365 days<br/>    change_feed_enabled                  = optional(bool, true)<br/>    change_feed_retention_days           = optional(number, 7)  # 0-146000 days<br/>    container_soft_delete_retention_days = optional(number, 30) # 1-365 days<br/>    point_in_time_restore_days           = optional(number, 7)<br/>    versioning_enabled                   = optional(bool, true)<br/>  })</pre> | <pre>{<br/>  "blob_soft_delete_retention_days": 30,<br/>  "change_feed_enabled": true,<br/>  "change_feed_retention_days": 7,<br/>  "container_soft_delete_retention_days": 30,<br/>  "point_in_time_restore_days": 7,<br/>  "versioning_enabled": true<br/>}</pre> | no |
| <a name="input_https_traffic_only_enabled"></a> [https\_traffic\_only\_enabled](#input\_https\_traffic\_only\_enabled) | Require HTTPS for REST traffic. Must be set to false for NFS Azure File shares, which do not support in-protocol TLS. | `bool` | `true` | no |
| <a name="input_identity_ids"></a> [identity\_ids](#input\_identity\_ids) | List of managed identity IDs to assign to the storage account. | `list(string)` | `[]` | no |
| <a name="input_infrastructure_encryption_enabled"></a> [infrastructure\_encryption\_enabled](#input\_infrastructure\_encryption\_enabled) | Enable infrastructure encryption for the storage account. | `bool` | `false` | no |
| <a name="input_is_nfs_mountable"></a> [is\_nfs\_mountable](#input\_is\_nfs\_mountable) | Enable NFSv3 and HNS protocol for the storage account in order to be mounted to AKS/nodes. In order to enable this, the account\_tier and the account\_kind must be set to a limited subset, refer to the Azure Docs(https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_account#is_hns_enabled-1) for more information. | `bool` | `false` | no |
| <a name="input_location"></a> [location](#input\_location) | Location of the resources. | `string` | n/a | yes |
| <a name="input_min_tls_version"></a> [min\_tls\_version](#input\_min\_tls\_version) | Minimum TLS version supported by the storage account. | `string` | `"TLS1_2"` | no |
| <a name="input_name"></a> [name](#input\_name) | Name of the storage account. | `string` | n/a | yes |
| <a name="input_network_rules"></a> [network\_rules](#input\_network\_rules) | Generally network rules should be managed outside this module, but when using `is_nfs_mountable` then a `network_rules` variable is required as Azure does not allow the creation of such accounts without `Deny`ing traffic from creation. | <pre>object({<br/>    virtual_network_subnet_ids = list(string)<br/>    ip_rules                   = list(string)<br/>    bypass                     = optional(list(string), ["Metrics", "Logging", "AzureServices"])<br/>    private_link_accesses = list(object({<br/>      endpoint_resource_id = string<br/>      endpoint_tenant_id   = string<br/>    }))<br/>  })</pre> | `null` | no |
| <a name="input_private_endpoints"></a> [private\_endpoints](#input\_private\_endpoints) | Private endpoints for the storage account, keyed by the target subresource name (e.g. "blob", "file"). Azure storage accounts only permit a single subresource per private endpoint, so each entry results in its own azurerm\_private\_endpoint. Preferred over the deprecated `private_endpoint`. Set `name` to override the Azure resource name (default: `<storage-name>-<subresource>-pe`); the private service connection name is derived as `<name without -pe suffix>-psc`. | <pre>map(object({<br/>    subnet_id           = string<br/>    private_dns_zone_id = string<br/>    location            = optional(string)<br/>    name                = optional(string)<br/>    tags                = optional(map(string), {})<br/>  }))</pre> | `{}` | no |
| <a name="input_public_network_access_enabled"></a> [public\_network\_access\_enabled](#input\_public\_network\_access\_enabled) | Enable public network access for the storage account. | `bool` | `false` | no |
| <a name="input_resource_group_name"></a> [resource\_group\_name](#input\_resource\_group\_name) | Name of the resource group to put the resources in. | `string` | n/a | yes |
| <a name="input_self_cmk"></a> [self\_cmk](#input\_self\_cmk) | Details for the self customer managed key. | <pre>object({<br/>    key_name                     = string<br/>    key_vault_id                 = string<br/>    key_type                     = optional(string, "RSA-HSM")<br/>    key_size                     = optional(number, 4096)<br/>    key_opts                     = optional(list(string), ["unwrapKey", "wrapKey"])<br/>    user_assigned_identity_id    = string<br/>    federated_identity_client_id = optional(string, null)<br/><br/>  })</pre> | `null` | no |
| <a name="input_shared_access_key_enabled"></a> [shared\_access\_key\_enabled](#input\_shared\_access\_key\_enabled) | Enable shared access key for the storage account. Defaults to false for improved security. Note that when disabled, terraform must be configured to use Azure Entra Authentication for the storage (https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_account.html#shared_access_key_enabled-1). Additionally, connection\_settings cannot be used when this is disabled. | `bool` | `false` | no |
| <a name="input_storage_account_tags"></a> [storage\_account\_tags](#input\_storage\_account\_tags) | Additional tags that apply only to the main storage account. These will be merged with the general tags variable. | `map(string)` | `{}` | no |
| <a name="input_storage_management_policy_default"></a> [storage\_management\_policy\_default](#input\_storage\_management\_policy\_default) | A simple abstraction of the most common properties for storage management lifecycle policies. If the simple implementation does not meet your needs, please open an issue. If you use this module to safe files that are rarely to never accessed again, opt for a very aggressive policy (starting already cool and archiving early). If you want to implement your own storage management policy, disable the default and use the output storage\_account\_id to implement your own policies. Note: Archive tier is only supported for LRS, GRS, and RA-GRS replication types. It is NOT supported for ZRS, GZRS, or RA-GZRS. The module will automatically skip archive tier for unsupported replication types. | <pre>object({<br/>    blob_to_cool_after_last_modified_days    = optional(number, 10)<br/>    blob_to_cold_after_last_modified_days    = optional(number, 50)<br/>    blob_to_archive_after_last_modified_days = optional(number, null)<br/>    blob_to_deleted_after_last_modified_days = optional(number, null)<br/>  })</pre> | <pre>{<br/>  "blob_to_archive_after_last_modified_days": null,<br/>  "blob_to_cold_after_last_modified_days": 50,<br/>  "blob_to_cool_after_last_modified_days": 10,<br/>  "blob_to_deleted_after_last_modified_days": null<br/>}</pre> | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags for the resources. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_backup_instance_id"></a> [backup\_instance\_id](#output\_backup\_instance\_id) | The ID of the backup instance |
| <a name="output_backup_policy_id"></a> [backup\_policy\_id](#output\_backup\_policy\_id) | The ID of the backup policy |
| <a name="output_backup_vault_id"></a> [backup\_vault\_id](#output\_backup\_vault\_id) | The ID of the backup vault |
| <a name="output_backup_vault_identity_principal_id"></a> [backup\_vault\_identity\_principal\_id](#output\_backup\_vault\_identity\_principal\_id) | The principal ID of the backup vault's managed identity. Use this to manually assign the 'Storage Account Backup Contributor' role when enable\_backup\_role\_assignment is false. |
| <a name="output_backup_vault_name"></a> [backup\_vault\_name](#output\_backup\_vault\_name) | The name of the backup vault |
| <a name="output_storage_account_connection_strings"></a> [storage\_account\_connection\_strings](#output\_storage\_account\_connection\_strings) | Connection strings for the storage account, provided for backward compatibility reasons. It is recommended to use Workload or Managed Identity authentication wherever possible |
| <a name="output_storage_account_id"></a> [storage\_account\_id](#output\_storage\_account\_id) | The ID of the storage account |
| <a name="output_storage_account_name"></a> [storage\_account\_name](#output\_storage\_account\_name) | The name of the storage account. Recommended only to be used for data sourcing as the Azure RM provider recommends using the ID instead for managing state. |
<!-- END_TF_DOCS -->

## Limitations

- This module as of now is not supporting [`azurerm_key_vault_managed_hardware_security_module` (HSM-backend Key Vaults)](https://registry.terraform.io/providers/hashicorp/azurerm/3.117.0/docs/resources/key_vault_managed_hardware_security_module).
- Future versions will ship with built-in [`azurerm_storage_container_immutability_policy`](https://registry.terraform.io/providers/hashicorp/azurerm/3.117.0/docs/resources/storage_container_immutability_policy).

## Archive Tier Support

The Archive access tier is **only supported** for the following replication types:
- **LRS** (Locally Redundant Storage)
- **GRS** (Geo-Redundant Storage)
- **RA-GRS** (Read-Access Geo-Redundant Storage)

The Archive tier is **NOT supported** for:
- **ZRS** (Zone-Redundant Storage) - Default in this module
- **GZRS** (Geo-Zone-Redundant Storage)
- **RA-GZRS** (Read-Access Geo-Zone-Redundant Storage)

**Why?** Archive tier storage is designed for cold data with longer retrieval times and doesn't require synchronous zone or regional redundancy. ZRS and related types replicate data synchronously across availability zones, which conflicts with how the Archive tier works.

**The module automatically handles this** by skipping the `tier_to_archive_after_days_since_modification_greater_than` setting when using unsupported replication types. If you need Archive tier support, change the `account_replication_type` to `LRS`, `GRS`, or `RA-GRS`.

**Compatibility with Unique AI:** Unique AI can currently not handle archived content/files/blobs gracefully, see [Use Cases Unique AI](#use-cases-unique-ai) for more information.

## Compatibility

| Module Version | Compatibility |
|---|---|
| `> 2.1.0` | `unique.ai`: `~> 2025.16` |

## Upgrading

### ~> `9.0.0`

#### `self_cmk` keys rotate to RSA-4096

`self_cmk.key_size` defaults to `4096` and `self_cmk.key_opts` to `["unwrapKey", "wrapKey"]`. A key that is not 2048 is named `<key_name>-<key_size>`, so the 4096 key never collides with the soft-deleted 2048 one.

**Impact:** callers that leave `key_size` unset rotate on the next apply, with no downtime and no manual steps:

1. Terraform creates `<key_name>-4096` in the same vault.
2. The storage account switches its customer-managed key to the new key in place; Azure re-wraps the account encryption key, data is not re-encrypted.
3. The 2048 key is deleted and stays recoverable in the vault for its soft-delete retention.

The user-assigned identity needs `Key Vault Crypto Service Encryption User` on the vault, not on the key. The plan shows the key as create-before-destroy replacement and `azurerm_storage_account_customer_managed_key` as in-place update. If it replaces the storage account, stop.

To keep the 2048 key, set `self_cmk.key_size = 2048`.

### ~> `5.0.0`

#### Tag separator changed to `@`

Starting with version `5.0.0`, the git tag separator has changed from `-` to `@` to unify Unique's release conventions. The new format is `azure-storage-account@5.0.0` instead of the previous `azure-storage-account-5.0.0`.

**Impact:** Update your Terraform module source references accordingly:

```hcl
# Old format (< 5.0.0)
module "storage" {
  source = "git::https://github.com/Unique-AG/terraform-modules.git//modules/azure-storage-account?ref=azure-storage-account-4.0.0"
}

# New format (>= 5.0.0)
module "storage" {
  source = "git::https://github.com/Unique-AG/terraform-modules.git//modules/azure-storage-account?ref=azure-storage-account@5.0.0"
}
```

#### `shared_access_key_enabled` now defaults to `false`

For improved security, `shared_access_key_enabled` now defaults to `false`. This is a **breaking change** for users who rely on:

1. **Connection strings** - The `connection_settings` variable and `storage_account_connection_strings` output require shared access keys. If you use these, you must explicitly set `shared_access_key_enabled = true`.

2. **SAS tokens** - Shared Access Signatures require shared access keys to be enabled.

3. **Terraform operations on storage** - When `shared_access_key_enabled = false`, the Azure provider must use Azure Entra (Azure AD) authentication. Configure the provider as documented in the [azurerm provider docs](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_account.html#shared_access_key_enabled-1).

**Migration options:**

**Option A: Keep shared access keys enabled (not recommended)**

If you rely on connection strings or SAS tokens, explicitly enable shared access keys:

```hcl
module "sa" {
  source = "..."

  shared_access_key_enabled = true
  # ... other configuration
}
```

**Option B: Migrate to Azure Entra authentication (recommended)**

1. Configure workloads to use Managed Identity or Workload Identity instead of connection strings
2. Remove `connection_settings` from your module configuration
3. Ensure your Terraform environment uses Azure Entra authentication for storage operations
4. Apply the upgrade

> [!NOTE]
> The module now validates that `connection_settings` cannot be used when `shared_access_key_enabled = false`.

### ~> `4.0.0`

Only users that have set `backup_vault.name` explictily are affected by this upgrade as the module now appends a random suffix to the backup vault by default. This behaviour can be modified by setting `backup_vault.random_suffix_enabled` respectively.

Users that have given a name to the backup vault before `4.0.0` will need to set `backup_vault.random_suffix_enabled = false` to avoid breaking changes.

### ~> `3.0.0`

> [!CAUTION]
> This upgrade is heavily breaking and users have two options outlined below.
> ```
>   ~ account_replication_type           = "LRS" -> "ZRS" # forces replacement
> ```

#### Manually perform the change of `account_replication_type` mostly
The new defaults in `3.0.0` make the account more resilient by default. Changing these properties via Terraform though leads to recreation. To circumvent that you can:

1. Upgrade in code
1. Run `terraform plan` and inspect diff
1. Perform changes on the account manually in the portal with the matching permissions
1. Repeat plan and inspection until no major diff or recreation remains
1. Apply and be in sync

> [!IMPORTANT]
> You are the owner of your infrastructure and liable for your data. Unique waives liability for wrongly executed upgrades that result in damage or data loss.

#### Upgrade variables to reflect current state

Manually adjust the `account_replication_type` to your previous value.

#### Other changes
Some minor variable changes must be performed, including.

- `deleted_retain_days` got moved to `data_protection_settings.blob_soft_delete_retention_days`
- `container_deleted_retain_days` got moved to `data_protection_settings.container_soft_delete_retention_days`