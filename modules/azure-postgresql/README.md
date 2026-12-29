
This Terraform module creates a PostgreSQL flexible server on Azure and configures the server's parameters and databases. It's designed to be reusable as a module, allowing you to easily deploy PostgreSQL servers with different configurations.

## 🚨 Default Monitoring Included

**This module automatically enables essential monitoring alerts by default:**
- **CPU Alert**: Triggers when CPU usage > 80% for 30+ minutes (Warning level)
- **Memory Alert**: Triggers when memory usage > 90% for 1+ hour (Error level)

No additional configuration required! Set `metric_alerts = {}` to disable if not needed.

## 🔄 Migration Guide

### ⚠️ Breaking Change: flex_pg_version Default (v6.0.0)

`flex_pg_version` defaults to `"18"` instead of `"14"`. Azure's standard support for PostgreSQL 14 ends on 31 January 2027; servers still on 14 after that are billed for extended support.

**Impact**:

- `flex_pg_version` set: nothing changes.
- `flex_pg_version` not set on a server running 14: the plan shows `version = "14" -> "18"` as an in-place update of `azurerm_postgresql_flexible_server`. Applying it runs Azure's [in-place major version upgrade](https://learn.microsoft.com/en-us/azure/postgresql/configure-maintain/concepts-major-version-upgrade), and the server is unavailable while it runs (14 to 17 minutes per server on Unique's production servers).

To stay on 14, set `flex_pg_version = "14"` before upgrading the module.

**Upgrading an existing server to 18**:

1. Check the [prerequisites](https://learn.microsoft.com/en-us/azure/postgresql/configure-maintain/concepts-major-version-upgrade): the server is `Ready`, it has no read replicas, and its extensions and clients support 18. Azure runs a pre-check first and aborts without changing the server if it fails.
2. Take an on-demand backup and apply it on its own, right before the upgrade, so the restore point is as recent as possible. If the module is already on v6.0.0, first pin `flex_pg_version` to the version the server runs now (for example `"14"`). The plan must show only the backup to add and no change to `azurerm_postgresql_flexible_server`. On-demand backups are not available on Burstable SKUs and expire with the server's backup retention.

   ```hcl
   resource "azurerm_postgresql_flexible_server_backup" "pre_pg18_upgrade" {
     name      = "pre-pg18-upgrade"
     server_id = module.<name>.postgresql_server_id
   }
   ```

3. In a maintenance window, set `flex_pg_version = "18"` and apply. The plan must show only the version change.
4. Drop the backup from the state without deleting it:
   - Terraform 1.7 or later: replace the resource block with the `removed` block below and apply. The plan must show the backup as no longer managed by Terraform, not destroyed. Keep the `removed` block until that apply has run.

     ```hcl
     removed {
       from = azurerm_postgresql_flexible_server_backup.pre_pg18_upgrade

       lifecycle {
         destroy = false
       }
     }
     ```

   - Older versions: delete the resource block and run `terraform state rm azurerm_postgresql_flexible_server_backup.pre_pg18_upgrade`. The next plan shows no change for the backup.

Restoring the backup creates a new server. Azure's documentation is contradictory about whether a restore from before the upgrade comes back on 14, so test it before you rely on it as a rollback.

### ⚠️ Breaking Change: self_cmk Default Key Size (v5.0.0)

`self_cmk.key_size` defaults to `4096` and `self_cmk.key_opts` to `["unwrapKey", "wrapKey"]`. Only new servers get the 4096 key.

**Impact** depends on how the server is encrypted:

- `self_cmk = null` (no CMK or a key passed via `customer_managed_key`): nothing changes. The key is managed by the caller; to move it to 4096 follow the rotation below.
- `self_cmk` with an explicit `key_size`: nothing changes.
- `self_cmk` without `key_size`: set `self_cmk.key_size = 2048` before upgrading. Otherwise Terraform replaces the key the server uses and the server becomes Inaccessible.

**Rotating an existing server to 4096**: the server switches keys in place, but Azure re-wraps the data encryption key asynchronously and the old key must stay available for [at least 2 hours](https://learn.microsoft.com/en-us/azure/postgresql/security/security-data-encryption).

1. In one apply, keep the old key and switch to a new one:
   - for `self_cmk`, move the module's key into the caller so the module does not destroy it, and replace `self_cmk` with `customer_managed_key`:

     ```hcl
     resource "azurerm_key_vault_key" "psql_2048" {
       name         = "<key_name>"
       key_vault_id = "<key_vault_id>"
       key_type     = "RSA-HSM"
       key_size     = 2048
       key_opts     = ["unwrapKey", "wrapKey"]
     }

     moved {
       from = module.<name>.azurerm_key_vault_key.psql-account-byok[0]
       to   = azurerm_key_vault_key.psql_2048
     }
     ```

   - create the 4096 key under a new name and point `customer_managed_key.key_vault_key_id` at it.

   The plan must show `azurerm_postgresql_flexible_server` as update in-place and destroy no key.
2. Remove the old key after the backup retention has passed and no restored server still uses it.

### ℹ️ Behavior Change: Default Monitoring Alerts (v2.1.0)

Starting with version 2.1.0, the module creates monitoring alerts by default. Prior to 2.1.0, no alerts were created automatically.

**Version Information:**
- **Current Version**: 2.1.0
- **Change**: Default metric alerts are now enabled
- **Previous Behavior (< 2.1.0)**: No monitoring alerts were created by default

#### Migrating from Previous Versions

**Important**: When upgrading, consider pinning to a specific version to control when you adopt behavior changes:

```hcl
module "postgresql" {
  source = "git::https://github.com/Unique-AG/terraform-modules.git//modules/azure-postgresql?ref=v2.1.0"
  # ... your configuration
}
```

Choose one of the following migration strategies:

**Option 1: Disable all alerts (maintain previous behavior)**
```hcl
module "postgresql" {
  source = "..."

  # Disable all default alerts to maintain previous behavior
  metric_alerts = {}

  # ... other configuration
}
```

**Option 2: Customize default alerts**
```hcl
module "postgresql" {
  source = "..."

  # Override default alert settings
  metric_alerts = {
    cpu_alert = {
      name        = "Custom CPU Alert"
      description = "Custom CPU alert description"
      severity    = 3
      criteria = {
        metric_name = "cpu_percent"
        aggregation = "Average"
        operator    = "GreaterThan"
        threshold   = 75  # Lower threshold
      }
    }
    # Memory alert will use defaults if not specified
  }

  # ... other configuration
}
```

**Option 3: Keep defaults with action groups**
```hcl
module "postgresql" {
  source = "..."

  # Keep default alerts but add notifications
  metric_alerts = {
    default_cpu_alert = {
      name        = "PostgreSQL High CPU Usage"
      description = "Alert when CPU usage is above 80% for more than 30 minutes"
      severity    = 2
      frequency   = "PT5M"
      window_size = "PT30M"
      criteria = {
        metric_name = "cpu_percent"
        aggregation = "Average"
        operator    = "GreaterThan"
        threshold   = 80
      }
      actions = [{
        action_group_id = azurerm_monitor_action_group.example.id
      }]
    }

    default_memory_alert = {
      name        = "PostgreSQL High Memory Usage"
      description = "Alert when memory usage is above 90% for more than 1 hour"
      severity    = 1
      frequency   = "PT15M"
      window_size = "PT1H"
      criteria = {
        metric_name = "memory_percent"
        aggregation = "Average"
        operator    = "GreaterThan"
        threshold   = 90
      }
      actions = [{
        action_group_id = azurerm_monitor_action_group.example.id
      }]
    }
  }

  # ... other configuration
}
```

### Default/external Action Group for alerts

You can supply module-level external Action Groups to be attached to alerts that do not explicitly define their own actions:

```hcl
module "postgresql" {
  source = "..."

  # Applies this Action Group to every alert that lacks its own actions/action_group_ids
  metric_alerts_external_action_group_ids = [
    azurerm_monitor_action_group.platform_ops.id,
  ]

  # Alerts that define actions take precedence and will not use the external list
  metric_alerts = {
    default_cpu_alert = {
      name     = "PostgreSQL High CPU Usage"
      criteria = {
        metric_name = "cpu_percent"
        aggregation = "Average"
        operator    = "GreaterThan"
        threshold   = 80
      }
      # No actions defined here -> will use external action group(s)
    }

    custom_memory_alert = {
      name     = "Custom Memory Alert"
      criteria = {
        metric_name = "memory_percent"
        aggregation = "Average"
        operator    = "GreaterThan"
        threshold   = 85
      }
      actions = [{
        action_group_id = azurerm_monitor_action_group.team_oncall.id
      }]
      # This alert defines actions -> these take precedence over external action groups
    }
  }
}
```

Precedence order for attaching action groups to alerts:
- Alert-level `actions` (highest precedence)
- Alert-level `action_group_ids` (back-compat)
- Module-level `metric_alerts_external_action_group_ids` (fallback)

#### Impact Assessment

Before upgrading:
1. **Review existing monitoring**: Check if you have external monitoring for PostgreSQL that might conflict
2. **Action groups**: Default alerts have no action groups, so they won't send notifications until configured
3. **Resource costs**: Additional monitoring alert resources will be created (minimal cost impact)

## Database debugging parameters

To improve database debugging and observability, the default `parameter_values` include the following server parameters:

| Parameter | Value | Purpose |
|-----------|-------|---------|
| `metrics.collector_database_activity` | `ON` | Enhanced metrics: collects per-database activity metrics. |
| `pgms_wait_sampling.query_capture_mode` | `ALL` | Query Store wait sampling: tracks wait events for all statements. |

Both are dynamic parameters, so they take effect without a server restart. They are not required for the server to run — if you override `parameter_values`, you may safely omit them; the server will still work.

> [!NOTE]
> Wait sampling only surfaces data while Query Store is enabled. Set `pg_qs.query_capture_mode` to `top` or `all` (via `parameter_values`) if you want the wait data to be queryable.

## Pre-requisites
- To deploy this module, you have at least the following permissions:
    + Reader of the subscription
    + Access to the [Key Vault where the Customer-Managed Key is stored](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_account_customer_managed_key) in case one is used
    + Contributor of the resource group

## [Examples](./examples)

## High Availability

<small>Added in `3.4.0` – set to `null` to keep old cost and SLA.</small>

Zone-redundant HA provisions a synchronous standby replica in a separate Availability Zone. Azure flips the DNS record to the standby on failover — your connection string stays the same, but active connections drop and must reconnect (worst case manually restarting affected deployments).

**What to expect during failover:**

- Planned failover: ~30s downtime
- Unplanned failover (zone outage): 60–120s downtime
- Data loss: zero (synchronous replication — transactions are confirmed on both nodes before being acknowledged)

**Cost:** enabling HA doubles the compute cost. Storage is shared and does not double.

## Private Link

<small>Added in `4.1.0`.</small>

Set `private_endpoint` to expose the server through a [private endpoint](https://learn.microsoft.com/en-us/azure/postgresql/network/concepts-networking-private-link) instead of (or in addition to) public access:

```hcl
module "postgresql" {
  source = "..."

  private_endpoint = {
    subnet_id           = azurerm_subnet.example.id
    private_dns_zone_id = azurerm_private_dns_zone.example.id # privatelink.postgres.database.azure.com
  }

  # ... other configuration
}
```

Private Link only works for servers using public access networking — it cannot be combined with VNet integration (`delegated_subnet_id`). See the [private-endpoint example](./examples/private-endpoint) for a full setup.

## Microsoft Entra authentication

<small>Added in `4.2.0`.</small>

Set `authentication` to let [Microsoft Entra principals](https://learn.microsoft.com/en-us/azure/postgresql/security/security-entra-concepts) log in. A workload then logs in with a workload identity token instead of a password:

```hcl
module "postgresql" {
  source = "..."

  authentication = {
    entra_auth_enabled    = true
    password_auth_enabled = true
    tenant_id             = data.azurerm_client_config.current.tenant_id
  }

  # ... other configuration
}
```

This module only enables Entra logins (`authentication`). It does not create Entra administrators and it does not create database roles. Both belong to your own configuration and automation, outside the module (see [DESIGN.md](../../DESIGN.md): role assignments are a Perimeter-layer concern and `azure-postgresql` is a Workloads module).

Creating a database role for a workload identity needs an Entra administrator principal: [only Microsoft Entra administrator users can create or enable users for Microsoft Entra ID-based authentication](https://learn.microsoft.com/en-us/azure/postgresql/security/security-entra-configure). The PostgreSQL password administrator cannot create Entra roles. Your automation runs as that administrator principal, a non-human identity that you register as Entra administrator outside the module. The module cannot check that an administrator exists or can sign in, so verify an administrator login before turning off password logins.

The workload's managed identity does not need to be an administrator: Microsoft recommends [not using the Entra administrator for regular database operations](https://learn.microsoft.com/en-us/azure/postgresql/security/security-entra-configure), because that role has elevated permissions such as `CREATEDB`. Use the administrator principal only for the role automation, not for the application.

The automation has to create a database role that carries the identity's name and is mapped to the identity's object id, for example with the `pgaadauth_create_principal` family of functions or an equivalent mechanism. The workload then [logs in](https://learn.microsoft.com/en-us/azure/postgresql/security/security-connect-with-managed-identity) with the identity name as the user and a Microsoft Entra access token as the password. Grants on application databases are managed with normal PostgreSQL roles and are outside this module.

To move a server off passwords:

1. Set `entra_auth_enabled = true` and keep `password_auth_enabled = true`.
2. Assign at least one Entra administrator outside the module.
3. Your automation, running as the Entra administrator principal, creates the database role for the workload identity and grants it the permissions the workload needs. The new role does not inherit the permissions of the password role.
4. Verify that the workload can reach its data with the new role, then switch clients to Entra logins.
5. Set `password_auth_enabled = false`. Run this as its own apply.

Turning on Microsoft Entra authentication restarts the server ([Microsoft documentation](https://learn.microsoft.com/en-us/azure/postgresql/security/security-entra-concepts)), so plan step 1 for a maintenance window.

Do not set `authentication` back to `null` on a server whose password logins are off. `null` leaves the server's login settings as they are, but the module then passes the admin login as if password logins were on, which the provider rejects while they are off. To turn password logins back on, set `password_auth_enabled = true` explicitly.

This module passes the admin login and password while password logins are on. The azurerm provider refuses them on create when password logins are off, so a new server starts with `password_auth_enabled = true` and turns it off in a later apply. While `password_auth_enabled = false` is set, the module does not pass the admin login, because Azure then stops returning it and the provider rejects setting it again. The module does not manage administrators, so nothing in it checks that one exists. The admin password and its Key Vault secrets stay, but the server no longer accepts them.

A server whose password logins are off cannot be replaced by Terraform. The provider refuses an admin password on create when password logins are off, and Terraform destroys the old server before it creates the new one, so a replacement (for example after changing `name`) would destroy the server and then fail. Turn password logins back on before changing anything that replaces the server, and keep `management_lock` set so an accidental destroy is blocked.

# Module

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.5 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | ~> 5 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | ~> 5 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [azurerm_key_vault_key.psql-account-byok](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_key) | resource |
| [azurerm_key_vault_secret.database_connection_strings](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_secret) | resource |
| [azurerm_key_vault_secret.host](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_secret) | resource |
| [azurerm_key_vault_secret.password](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_secret) | resource |
| [azurerm_key_vault_secret.port](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_secret) | resource |
| [azurerm_key_vault_secret.username](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_secret) | resource |
| [azurerm_management_lock.can_not_delete_server](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/management_lock) | resource |
| [azurerm_monitor_metric_alert.postgres_metric_alerts](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_metric_alert) | resource |
| [azurerm_postgresql_flexible_server.apfs](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/postgresql_flexible_server) | resource |
| [azurerm_postgresql_flexible_server_configuration.parameters](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/postgresql_flexible_server_configuration) | resource |
| [azurerm_postgresql_flexible_server_database.destroy_prevented_database](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/postgresql_flexible_server_database) | resource |
| [azurerm_postgresql_flexible_server_database.destroyable_database](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/postgresql_flexible_server_database) | resource |
| [azurerm_private_endpoint.pe](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint) | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_admin_password"></a> [admin\_password](#input\_admin\_password) | The Password associated with the administrator\_login for the PostgreSQL Flexible Server | `string` | n/a | yes |
| <a name="input_administrator_login"></a> [administrator\_login](#input\_administrator\_login) | The Administrator login for the PostgreSQL Flexible Server | `string` | n/a | yes |
| <a name="input_authentication"></a> [authentication](#input\_authentication) | Login methods the server accepts. Null leaves the server's login settings as they are (a new server gets password only), but the module then passes the admin login as if password logins were on, so do not set null on a server whose password logins are off; set password\_auth\_enabled = true to turn them back on. Set entra\_auth\_enabled to allow Microsoft Entra logins (managed identities, groups, users). Set password\_auth\_enabled to false so only Entra logins work. This module does not manage Entra administrators: assign at least one outside the module and verify an administrator login before turning passwords off. The azurerm provider refuses an admin login on create when password logins are off, so turn them off on an existing server; while password\_auth\_enabled is false the module does not pass the admin login. | <pre>object({<br/>    entra_auth_enabled    = optional(bool, false)<br/>    password_auth_enabled = optional(bool, true)<br/>    tenant_id             = optional(string)<br/>  })</pre> | `null` | no |
| <a name="input_auto_grow_enabled"></a> [auto\_grow\_enabled](#input\_auto\_grow\_enabled) | Specifies whether the PostgreSQL Flexible Server should be automatically grow the storage. | `string` | `true` | no |
| <a name="input_customer_managed_key"></a> [customer\_managed\_key](#input\_customer\_managed\_key) | Customer managed key properties for the storage account. Refer to the readme for more information on what is needed to enable customer-managed key encryption. It is recommended to not use key\_version unless you have a specific reason to do so as leaving it out will allow automatic key rotation. The key\_vault\_id must be accessible to the user\_assigned\_identity\_id. | <pre>object({<br/>    key_vault_key_id          = string<br/>    user_assigned_identity_id = string<br/>  })</pre> | `null` | no |
| <a name="input_database_connection_string_secret_prefix"></a> [database\_connection\_string\_secret\_prefix](#input\_database\_connection\_string\_secret\_prefix) | Prefix of the secret containing the full connection string. The full name of the secret is this prefix + database name | `string` | `"database-url-"` | no |
| <a name="input_databases"></a> [databases](#input\_databases) | Map of databases and its properties | <pre>map(<br/>    object({<br/>      name            = string<br/>      collation       = optional(string, null)<br/>      charset         = optional(string, null)<br/>      lifecycle       = optional(bool, false)<br/>      prevent_destroy = optional(bool, true)<br/>    })<br/>  )</pre> | `{}` | no |
| <a name="input_delegated_subnet_id"></a> [delegated\_subnet\_id](#input\_delegated\_subnet\_id) | The ID of the delegated subnet. | `string` | `null` | no |
| <a name="input_flex_pg_backup_retention_days"></a> [flex\_pg\_backup\_retention\_days](#input\_flex\_pg\_backup\_retention\_days) | The number of days to retain backups for the PostgreSQL server. | `number` | `14` | no |
| <a name="input_flex_pg_version"></a> [flex\_pg\_version](#input\_flex\_pg\_version) | The version of the PostgreSQL server. | `string` | `"18"` | no |
| <a name="input_flex_sku"></a> [flex\_sku](#input\_flex\_sku) | The SKU for the PostgreSQL server. | `string` | `"GP_Standard_D2ds_v5"` | no |
| <a name="input_flex_storage_mb"></a> [flex\_storage\_mb](#input\_flex\_storage\_mb) | The storage size in MB for the PostgreSQL server. | `number` | `32768` | no |
| <a name="input_high_availability"></a> [high\_availability](#input\_high\_availability) | High availability configuration. Set to null to disable entirely. | <pre>object({<br/>    mode                      = optional(string, "ZoneRedundant")<br/>    standby_availability_zone = optional(string, null)<br/>  })</pre> | `{}` | no |
| <a name="input_host_secret_name"></a> [host\_secret\_name](#input\_host\_secret\_name) | Name of the secret containing the host | `string` | `null` | no |
| <a name="input_identity_ids"></a> [identity\_ids](#input\_identity\_ids) | List of managed identity IDs to assign to the storage account. | `list(string)` | `[]` | no |
| <a name="input_key_vault_id"></a> [key\_vault\_id](#input\_key\_vault\_id) | The ID of the Key Vault where the secrets will be stored | `string` | `null` | no |
| <a name="input_location"></a> [location](#input\_location) | The location where the resources will be deployed. | `string` | n/a | yes |
| <a name="input_maintenance_window"></a> [maintenance\_window](#input\_maintenance\_window) | Maintenance window properties for the PostgreSQL server. Null sets the window to System-Managed. | <pre>object({<br/>    day_of_week  = optional(number)<br/>    start_hour   = optional(number)<br/>    start_minute = optional(number)<br/>  })</pre> | <pre>{<br/>  "day_of_week": 0,<br/>  "start_hour": 3,<br/>  "start_minute": 15<br/>}</pre> | no |
| <a name="input_management_lock"></a> [management\_lock](#input\_management\_lock) | Management lock properties for the PostgreSQL server. Once created, the lock can't be destroyed by code, only manually via the Portal or other manual, PIM-enabled, means. Null disables the lock. | <pre>object({<br/>    name  = optional(string)<br/>    notes = optional(string)<br/>  })</pre> | <pre>{<br/>  "name": "TerraformModuleLock-CanNotDelete",<br/>  "notes": "Lock from the terraform module that prevents deletion of the Database Server. The lock, once created, can't be destroyed by the module itself with terraform, only manually via the Portal or other manual, PIM-enabled, means."<br/>}</pre> | no |
| <a name="input_metric_alerts"></a> [metric\_alerts](#input\_metric\_alerts) | Map of metric alerts to create for the PostgreSQL server. By default, includes CPU (>80% for 30min) and memory (>90% for 1h) alerts. Set to {} to disable all default alerts. | <pre>map(object({<br/>    name                     = string<br/>    description              = optional(string, "")<br/>    severity                 = optional(number, 3)<br/>    frequency                = optional(string, "PT5M")<br/>    window_size              = optional(string, "PT15M")<br/>    enabled                  = optional(bool, true)<br/>    auto_mitigate            = optional(bool, true)<br/>    target_resource_type     = optional(string, null)<br/>    target_resource_location = optional(string, null)<br/><br/>    # Static criteria (one of criteria, dynamic_criteria, or application_insights_web_test_location_availability_criteria must be specified)<br/>    criteria = optional(object({<br/>      metric_namespace       = optional(string, "Microsoft.DBforPostgreSQL/flexibleServers")<br/>      metric_name            = string<br/>      aggregation            = string<br/>      operator               = string<br/>      threshold              = number<br/>      skip_metric_validation = optional(bool, false)<br/>      dimension = optional(list(object({<br/>        name     = string<br/>        operator = string # Include, Exclude, StartsWith<br/>        values   = list(string)<br/>      })), [])<br/>    }))<br/><br/>    # Dynamic criteria (alternative to static criteria)<br/>    dynamic_criteria = optional(object({<br/>      metric_namespace         = optional(string, "Microsoft.DBforPostgreSQL/flexibleServers")<br/>      metric_name              = string<br/>      aggregation              = string<br/>      operator                 = string<br/>      alert_sensitivity        = optional(string, "Medium")<br/>      evaluation_total_count   = optional(number, 4)<br/>      evaluation_failure_count = optional(number, 4)<br/>      ignore_data_before       = optional(string, null)<br/>      skip_metric_validation   = optional(bool, false)<br/>      dimension = optional(list(object({<br/>        name     = string<br/>        operator = string # Include, Exclude, StartsWith<br/>        values   = list(string)<br/>      })), [])<br/>    }))<br/><br/>    # Application Insights web test location availability criteria (alternative to other criteria types)<br/>    application_insights_web_test_location_availability_criteria = optional(object({<br/>      web_test_id           = string<br/>      component_id          = string<br/>      failed_location_count = number<br/>    }))<br/><br/>    # Actions configuration<br/>    actions = optional(list(object({<br/>      action_group_id    = string<br/>      webhook_properties = optional(map(string), {})<br/>    })), [])<br/><br/>    # Backward compatibility - will be deprecated in favor of actions<br/>    action_group_ids = optional(list(string), [])<br/>  }))</pre> | <pre>{<br/>  "default_absence_alert": {<br/>    "criteria": {<br/>      "aggregation": "Maximum",<br/>      "metric_name": "is_db_alive",<br/>      "operator": "LessThan",<br/>      "threshold": 1<br/>    },<br/>    "description": "Alert when Database Is Alive metric drops to 0.",<br/>    "enabled": true,<br/>    "frequency": "PT5M",<br/>    "name": "PostgreSQL Heartbeat Absent",<br/>    "severity": 1,<br/>    "window_size": "PT15M"<br/>  },<br/>  "default_cpu_alert": {<br/>    "criteria": {<br/>      "aggregation": "Average",<br/>      "metric_name": "cpu_percent",<br/>      "operator": "GreaterThan",<br/>      "threshold": 80<br/>    },<br/>    "description": "Alert when CPU usage is above 80% for more than 30 minutes",<br/>    "enabled": true,<br/>    "frequency": "PT5M",<br/>    "name": "PostgreSQL High CPU Usage",<br/>    "severity": 2,<br/>    "window_size": "PT30M"<br/>  },<br/>  "default_memory_alert": {<br/>    "criteria": {<br/>      "aggregation": "Average",<br/>      "metric_name": "memory_percent",<br/>      "operator": "GreaterThan",<br/>      "threshold": 90<br/>    },<br/>    "description": "Alert when memory usage is above 90% for more than 1 hour",<br/>    "enabled": true,<br/>    "frequency": "PT15M",<br/>    "name": "PostgreSQL High Memory Usage",<br/>    "severity": 1,<br/>    "window_size": "PT1H"<br/>  }<br/>}</pre> | no |
| <a name="input_metric_alerts_external_action_group_ids"></a> [metric\_alerts\_external\_action\_group\_ids](#input\_metric\_alerts\_external\_action\_group\_ids) | List of external Action Group IDs to apply to all metric alerts that do not explicitly define actions or action\_group\_ids. If an alert defines actions or action\_group\_ids, those take precedence. | `list(string)` | n/a | yes |
| <a name="input_name"></a> [name](#input\_name) | The name of the PostgreSQL server resource. | `string` | n/a | yes |
| <a name="input_parameter_values"></a> [parameter\_values](#input\_parameter\_values) | values for the server configuration parameters | `map(string)` | <pre>{<br/>  "azure.extensions": "PG_STAT_STATEMENTS,PG_TRGM",<br/>  "enable_seqscan": "off",<br/>  "max_connections": "400",<br/>  "metrics.collector_database_activity": "ON",<br/>  "pgms_wait_sampling.query_capture_mode": "ALL"<br/>}</pre> | no |
| <a name="input_password_secret_name"></a> [password\_secret\_name](#input\_password\_secret\_name) | Name of the secret containing the admin password | `string` | `null` | no |
| <a name="input_port_secret_name"></a> [port\_secret\_name](#input\_port\_secret\_name) | Name of the secret containing the port | `string` | `null` | no |
| <a name="input_postgresql_server_tags"></a> [postgresql\_server\_tags](#input\_postgresql\_server\_tags) | Additional tags that apply only to the PostgreSQL server. These will be merged with the general tags variable. | `map(string)` | `{}` | no |
| <a name="input_private_dns_zone_id"></a> [private\_dns\_zone\_id](#input\_private\_dns\_zone\_id) | The ID of the private DNS zone. | `string` | `null` | no |
| <a name="input_private_endpoint"></a> [private\_endpoint](#input\_private\_endpoint) | Configuration for a private endpoint (Private Link) to the PostgreSQL Flexible Server. When specified, creates a private endpoint in the given subnet and registers it in the given private DNS zone (privatelink.postgres.database.azure.com). Cannot be combined with VNet integration (delegated\_subnet\_id). | <pre>object({<br/>    subnet_id           = string<br/>    private_dns_zone_id = string<br/>    location            = optional(string)<br/>    tags                = optional(map(string), {})<br/>  })</pre> | `null` | no |
| <a name="input_public_network_access_enabled"></a> [public\_network\_access\_enabled](#input\_public\_network\_access\_enabled) | Specifies whether this PostgreSQL Flexible Server is publicly accessible. Defaults to false | `string` | `false` | no |
| <a name="input_resource_group_name"></a> [resource\_group\_name](#input\_resource\_group\_name) | The name of the resource group where the resources will be created. | `string` | n/a | yes |
| <a name="input_secrets_tags"></a> [secrets\_tags](#input\_secrets\_tags) | Tags that apply to the secrets. Can be used to trigger a terraform refresh of the secrets. | `map(string)` | `{}` | no |
| <a name="input_self_cmk"></a> [self\_cmk](#input\_self\_cmk) | Details for the self customer managed key. | <pre>object({<br/>    key_name                  = string<br/>    key_vault_id              = string<br/>    key_type                  = optional(string, "RSA-HSM")<br/>    key_size                  = optional(number, 4096)<br/>    key_opts                  = optional(list(string), ["unwrapKey", "wrapKey"])<br/>    user_assigned_identity_id = string<br/><br/>  })</pre> | `null` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags for the resources. | `map(string)` | `{}` | no |
| <a name="input_timeouts"></a> [timeouts](#input\_timeouts) | Timeout properties of the database | <pre>object({<br/>    create = optional(string)<br/>    read   = optional(string)<br/>    update = optional(string)<br/>    delete = optional(string)<br/>  })</pre> | <pre>{<br/>  "update": "30m"<br/>}</pre> | no |
| <a name="input_username_secret_name"></a> [username\_secret\_name](#input\_username\_secret\_name) | Name of the secret containing the admin username | `string` | `null` | no |
| <a name="input_zone"></a> [zone](#input\_zone) | (Optional) Specifies the Availability Zone in which the PostgreSQL Flexible Server should be located. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_database_connection_strings_secret_name"></a> [database\_connection\_strings\_secret\_name](#output\_database\_connection\_strings\_secret\_name) | The names of the secrets containing the full connection strings to the databases, including the admin username and password |
| <a name="output_host_secret_name"></a> [host\_secret\_name](#output\_host\_secret\_name) | The name of the secret containing the hostname |
| <a name="output_password_secret_name"></a> [password\_secret\_name](#output\_password\_secret\_name) | The name of the secret containing the admin password |
| <a name="output_port_secret_name"></a> [port\_secret\_name](#output\_port\_secret\_name) | The name of the secret containing the port |
| <a name="output_postgresql_server_fqdn"></a> [postgresql\_server\_fqdn](#output\_postgresql\_server\_fqdn) | The FQDN of the PostgreSQL server |
| <a name="output_postgresql_server_id"></a> [postgresql\_server\_id](#output\_postgresql\_server\_id) | The ID of the PostgreSQL server |
| <a name="output_username_secret_name"></a> [username\_secret\_name](#output\_username\_secret\_name) | The name of the secret containing the admin username |
<!-- END_TF_DOCS -->

## Upgrading

### ~> `3.0.0`

No change in is breaking ✅

- `storage_mb` is now `lifecycle.ignore_changes` users of the module that don't have auto-grown enabled will need to manually update their configuration once their server grew its storage.
- `metric_alerts_external_action_group_ids` must now be provided. Users not wanting alerts must explicitly `[]` empty the list (`metric_alerts_external_action_group_ids = []`).
