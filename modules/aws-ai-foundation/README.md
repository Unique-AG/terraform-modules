# aws-ai-foundation

The base of an AI services account in one Region: a customer managed KMS key for each purpose, the account's alert topic, and the log group for model invocation records. Later layers use the keys, publish to the topic and turn invocation logging on; they don't change them.

The module creates:

- the **data key**, for client content: the MCP gateway. Its policy names no AWS service;
- the **logs key**, for the account's log groups: model invocation logs and the canary's. Only CloudWatch Logs uses it, for this account's log groups in this Region;
- the **alerts key** and the **alert topic** it encrypts. CloudWatch alarms in this account and Region may publish to it, only over TLS;
- the **invocation log group**, under the logs key, kept for 90 days by default, and the **role Amazon Bedrock assumes** to write to it. Only Amazon Bedrock, for this account and Region, may assume the role, and it may write only Bedrock's stream in that log group.

Every key rotates, and Terraform won't destroy a key or the log group. Each key policy lets IAM policies in the account grant the key's use, so a role in a later layer, such as the MCP gateway's service role, gets its key permissions from its own policy.

## Using it in a layer

- Call it once for each Region the account serves. CloudWatch alarms publish only to a topic in their own Region, so each Region has its own alert topic, log group and logging role.
- Take the names from the naming module, for example `"${module.naming.kms_alias_prefix}-ai-data"` for an alias and `"${module.naming.id}-ai-alerts"` for the topic. IAM is global, so each Region's logging role needs a name of its own.
- Set the required tags, and the account's `data:Classification` tag from the installation it serves, once in the provider's `default_tags`.
- Publish the key and topic ARNs, the log group's name and the logging role's ARN to the later layers (IAC-08). The `ai` layer passes the last two to `aws-ai-inference`, which turns invocation logging on.
- The account's Atlantis apply role must be allowed to write the logging role, and to set the permissions boundary if the account requires one.
- The topic has no subscription. The monitoring layer subscribes the platform team's alert channel.

## Scanner exceptions

Each is written at the resource, with `#checkov:skip` or `#trivy:ignore`, and needs the approval of a code owner who isn't the author (AWS-STANDARD.md, Exceptions).

| Rule | Resources | Reason | Compensating control | Revisit |
|---|---|---|---|---|
| `CKV_AWS_338` (log groups keep a year) | `aws_cloudwatch_log_group.invocations` | Invocation records are kept for the period the installation's contract sets, 90 days unless it sets another. | Retention is set in code, by `invocation_log_retention_in_days`. | When the contract's period for these records changes. |

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.12 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.0 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_aws"></a> [aws](#provider\_aws) | ~> 6.0 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [aws_cloudwatch_log_group.invocations](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_iam_role.invocation_logging](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.invocation_logging](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_kms_alias.alerts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_alias) | resource |
| [aws_kms_alias.data](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_alias) | resource |
| [aws_kms_alias.logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_alias) | resource |
| [aws_kms_key.alerts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_key) | resource |
| [aws_kms_key.data](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_key) | resource |
| [aws_kms_key.logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_key) | resource |
| [aws_sns_topic.alerts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic) | resource |
| [aws_sns_topic_policy.alerts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic_policy) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_invocation_log_retention_in_days"></a> [invocation\_log\_retention\_in\_days](#input\_invocation\_log\_retention\_in\_days) | Days the invocation log group keeps invocation records: 90 unless the installation's contract sets another period. | `number` | `90` | no |
| <a name="input_key_deletion_window_in_days"></a> [key\_deletion\_window\_in\_days](#input\_key\_deletion\_window\_in\_days) | Days a key waits after it's scheduled for deletion, during which the deletion can be cancelled. | `number` | `30` | no |
| <a name="input_names"></a> [names](#input\_names) | Names from the naming module: the alias of each key without the alias/ prefix, the alert topic's name, the invocation log group's name, and the name of the role Amazon Bedrock writes invocation logs with. | <pre>object({<br/>    data_key_alias          = string<br/>    logs_key_alias          = string<br/>    alerts_key_alias        = string<br/>    alerts_topic            = string<br/>    invocation_log_group    = string<br/>    invocation_logging_role = string<br/>  })</pre> | n/a | yes |
| <a name="input_permissions_boundary_arn"></a> [permissions\_boundary\_arn](#input\_permissions\_boundary\_arn) | Permissions boundary for the invocation logging role, or null for none. The account's apply role may require one on every role it writes. | `string` | n/a | yes |
| <a name="input_region"></a> [region](#input\_region) | Region for the keys and the topic, or null for the provider's Region. An account that serves several Regions calls the module once for each. | `string` | `null` | no |
| <a name="input_role_path"></a> [role\_path](#input\_role\_path) | IAM path for the invocation logging role. An account may put its AI roles under their own path. | `string` | `"/"` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_alerts_key_arn"></a> [alerts\_key\_arn](#output\_alerts\_key\_arn) | ARN of the key that encrypts the alert topic |
| <a name="output_alerts_topic_arn"></a> [alerts\_topic\_arn](#output\_alerts\_topic\_arn) | ARN of the account's alert topic in this Region, for alarm notifications |
| <a name="output_data_key_arn"></a> [data\_key\_arn](#output\_data\_key\_arn) | ARN of the key for client content: the MCP gateway |
| <a name="output_invocation_log_group_arn"></a> [invocation\_log\_group\_arn](#output\_invocation\_log\_group\_arn) | ARN of the invocation log group |
| <a name="output_invocation_log_group_name"></a> [invocation\_log\_group\_name](#output\_invocation\_log\_group\_name) | Name of the invocation log group, for the ai layer's invocation logging setting |
| <a name="output_invocation_logging_role_arn"></a> [invocation\_logging\_role\_arn](#output\_invocation\_logging\_role\_arn) | ARN of the role Amazon Bedrock writes invocation logs with, for the ai layer's invocation logging setting |
| <a name="output_logs_key_arn"></a> [logs\_key\_arn](#output\_logs\_key\_arn) | ARN of the key for log groups: model invocation logs and the canary's |
| <a name="output_region"></a> [region](#output\_region) | Region of the keys and the topic |
<!-- END_TF_DOCS -->
