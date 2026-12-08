# aws-ai-foundation

The base of an AI services account in one Region: a customer managed KMS key for each purpose and the account's alert topic. Later layers use the keys and publish to the topic; they don't change them.

The module creates:

- the **data key**, for client content: model invocation bodies over 100 KB and binary data in S3, and the MCP gateway. Amazon Bedrock may use it to deliver invocation logs in this account and Region, and CloudWatch's log delivery to deliver the gateway's logs;
- the **logs key**, for the account's log groups: model invocation logs, the gateways' and the canary's. Only CloudWatch Logs uses it, for this account's log groups in this Region;
- the **alerts key** and the **alert topic** it encrypts. The services given in `alert_publishers` (CloudWatch alarms, AWS Budgets) may publish for this account only, and only over TLS.

Every key rotates, and Terraform won't destroy it. Each key policy lets IAM policies in the account grant the key's use, so a role in a later layer, such as the MCP gateway's service role, gets its key permissions from its own policy.

## Using it in a layer

- Call it once for each Region the account serves. CloudWatch alarms publish only to a topic in their own Region, so each Region has its own alert topic.
- Take the names from the naming module, for example `"${module.naming.kms_alias_prefix}-ai-data"` for an alias and `"${module.naming.id}-ai-alerts"` for the topic.
- Set the required tags, and the account's `data:Classification` tag from the installation it serves, once in the provider's `default_tags`.
- Publish the key and topic ARNs to the later layers (IAC-08).
- The topic has no subscription. The monitoring layer subscribes the platform team's alert channel.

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
| <a name="input_alert_publishers"></a> [alert\_publishers](#input\_alert\_publishers) | AWS services that publish to the alert topic: cloudwatch for alarms, budgets for budget notifications and actions. | `set(string)` | n/a | yes |
| <a name="input_key_deletion_window_in_days"></a> [key\_deletion\_window\_in\_days](#input\_key\_deletion\_window\_in\_days) | Days a key waits after it's scheduled for deletion, during which the deletion can be cancelled. | `number` | `30` | no |
| <a name="input_names"></a> [names](#input\_names) | Names from the naming module: the alias of each key without the alias/ prefix, and the alert topic's name. | <pre>object({<br/>    data_key_alias   = string<br/>    logs_key_alias   = string<br/>    alerts_key_alias = string<br/>    alerts_topic     = string<br/>  })</pre> | n/a | yes |
| <a name="input_region"></a> [region](#input\_region) | Region for the keys and the topic, or null for the provider's Region. An account that serves several Regions calls the module once for each. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_alerts_key_arn"></a> [alerts\_key\_arn](#output\_alerts\_key\_arn) | ARN of the key that encrypts the alert topic |
| <a name="output_alerts_topic_arn"></a> [alerts\_topic\_arn](#output\_alerts\_topic\_arn) | ARN of the account's alert topic in this Region, for alarm and budget notifications |
| <a name="output_data_key_arn"></a> [data\_key\_arn](#output\_data\_key\_arn) | ARN of the key for client content: the bucket for large model invocation bodies and the MCP gateway |
| <a name="output_logs_key_arn"></a> [logs\_key\_arn](#output\_logs\_key\_arn) | ARN of the key for log groups: model invocation logs, the gateways' and the canary's |
| <a name="output_region"></a> [region](#output\_region) | Region of the keys and the topic |
<!-- END_TF_DOCS -->
