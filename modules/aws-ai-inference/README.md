# aws-ai-inference

Model access, invocation logging and the spend limit of an AI services account. It is the account's `ai` layer and comes after the foundation and federation layers.

The module creates, in each source Region it's given:

- the **application inference profiles**, each a copy of a system-defined inference profile (such as `us.` or `global.`) or of a foundation model. The account's callers invoke models only through these profiles, and their charges show per profile;
- **quota increase requests** at 1.5 times the expected peak, for Amazon Bedrock and Amazon Bedrock AgentCore quotas;
- **model invocation logging**: each call's record, with its prompt and answer, goes to a log group under the account's logs key; text, image, embedding and video data are all on; bodies over 100 KB and image and video data go to the Region's bucket under the data key. Both keep them for 90 days by default; in the bucket, S3 removes the expired content a day or more later. The bucket is private, versioned, refuses requests without TLS, and only Amazon Bedrock in this account and Region writes to it.

Once for the account:

- the **role Amazon Bedrock assumes** to write to the invocation log groups;
- the **monthly cost budget**, which notifies the alert topic and the client's owner at 80% and 100% of actual and forecast spend;
- for a **hard spend limit**, an AWS Budgets action that, at 100% of actual spend, attaches a Deny on model and search calls to the roles in `budget.stop_role_arns`, with the role Budgets assumes to do it. That role may attach and detach only that policy, and only on those roles. AWS detaches the policy at the start of the next budget period; an operator can lift it earlier by reversing the action, as a recorded change.

## Using it in a layer

- Pass each Region's keys from the foundation layer, and take every name from the naming module.
- Stop the gateway, search and MCP gateway roles, never the canary's, so monitoring keeps running while the limit holds. Their own permissions must stay in inline policies, and no layer may manage their attached policies exclusively, or the next apply removes the Deny.
- Apply this layer once the roles in `budget.stop_role_arns` exist, or add the MCP gateway's role after the gateways layer is applied.
- The account's Atlantis apply role must be allowed to write the two roles and the Deny policy, to pass the Budgets role, and to set the permissions boundary if the account requires one.
- A quota request above the current value opens a case with AWS. A quota already at or above the request keeps its value, and lowering a request never lowers a quota. If AWS grants less than asked, or denies it, lower `expected_peak` until 1.5 times it, rounded up, is no more than the granted value, such as 100 for a grant of 150; otherwise each apply asks again.

## Not checked before the first apply

- Amazon Bedrock may add its own statement to the bucket policy when logging is first configured, if the apply role may change bucket policies. The module's statement already grants the same write, so a later plan that shows the bucket policy changing shows Bedrock's addition.
- The Budgets action takes role names. Whether AWS Budgets checks at creation that they exist isn't documented.

## Scanner exceptions

Each is written at the resource, with `#checkov:skip` or `#trivy:ignore`, and needs the approval of a code owner who isn't the author (AWS-STANDARD.md, Exceptions).

| Rule | Resources | Reason | Compensating control | Revisit |
|---|---|---|---|---|
| `CKV_AWS_338` (log groups keep a year) | `aws_cloudwatch_log_group.invocations` | Logs that can hold content are kept 90 days. A year would keep client prompts and answers longer than their purpose needs. | Retention is set in code, by `invocation_log_retention_in_days`. | When the period for logs with content changes. |
| `CKV_AWS_18`, Trivy `AVD-AWS-0089` (server access logs) | `aws_s3_bucket.invocation_bodies` | Only Amazon Bedrock writes to this bucket, and the module isn't given a bucket for access logs. | The bucket policy admits only Amazon Bedrock's writes from this account and Region, and refuses requests without TLS. Objects are encrypted under the data key. | If the module is given a bucket for access logs. |
| `CKV_AWS_144` (cross-Region replication) | `aws_s3_bucket.invocation_bodies` | Invocation content stays in the Region of the call, and expires after the retention period. | Only Amazon Bedrock writes, and versioning keeps a replaced or deleted object for at least a day. | If logs may be kept in a second Region. |
| `CKV2_AWS_62` (event notifications) | `aws_s3_bucket.invocation_bodies` | Nothing processes a delivery as it lands; the bodies are read only in an investigation. | Amazon Bedrock reports failed deliveries in the `ModelInvocationLogsS3DeliveryFailure` metric. | If a consumer of deliveries is added. |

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
| [aws_bedrock_inference_profile.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/bedrock_inference_profile) | resource |
| [aws_bedrock_model_invocation_logging_configuration.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/bedrock_model_invocation_logging_configuration) | resource |
| [aws_budgets_budget.account](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/budgets_budget) | resource |
| [aws_budgets_budget_action.stop](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/budgets_budget_action) | resource |
| [aws_cloudwatch_log_group.invocations](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_iam_policy.budget_stop](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_policy) | resource |
| [aws_iam_role.budget_stop](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.invocation_logging](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.budget_stop](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy.invocation_logging](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_s3_bucket.invocation_bodies](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket) | resource |
| [aws_s3_bucket_lifecycle_configuration.invocation_bodies](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_lifecycle_configuration) | resource |
| [aws_s3_bucket_ownership_controls.invocation_bodies](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_ownership_controls) | resource |
| [aws_s3_bucket_policy.invocation_bodies](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_policy) | resource |
| [aws_s3_bucket_public_access_block.invocation_bodies](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_public_access_block) | resource |
| [aws_s3_bucket_server_side_encryption_configuration.invocation_bodies](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_server_side_encryption_configuration) | resource |
| [aws_s3_bucket_versioning.invocation_bodies](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_versioning) | resource |
| [aws_servicequotas_service_quota.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/servicequotas_service_quota) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_servicequotas_service_quota.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/servicequotas_service_quota) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_budget"></a> [budget](#input\_budget) | The account's monthly cost budget in USD. Notifications at 80% and 100% of actual and forecast spend go to the alert<br/>topic and the contacts (the client's owner). With spend\_limit hard, an AWS Budgets action at 100% of actual spend<br/>attaches a Deny on model and search calls to stop\_role\_arns (the gateway, search and MCP gateway roles, never the<br/>canary), through the role stop\_role\_name and the policy stop\_policy\_name. | <pre>object({<br/>    name             = string<br/>    monthly_limit    = number<br/>    spend_limit      = string<br/>    alert_topic_arn  = string<br/>    contacts         = list(string)<br/>    stop_role_arns   = optional(list(string), [])<br/>    stop_role_name   = optional(string)<br/>    stop_policy_name = optional(string)<br/>  })</pre> | n/a | yes |
| <a name="input_invocation_log_retention_in_days"></a> [invocation\_log\_retention\_in\_days](#input\_invocation\_log\_retention\_in\_days) | Days the invocation log group and the bucket keep invocation logs: 90 unless the installation's contract sets another period. | `number` | `90` | no |
| <a name="input_invocation_logging_role_name"></a> [invocation\_logging\_role\_name](#input\_invocation\_logging\_role\_name) | Name of the role Amazon Bedrock assumes to write invocation logs to the log groups. | `string` | n/a | yes |
| <a name="input_permissions_boundary_arn"></a> [permissions\_boundary\_arn](#input\_permissions\_boundary\_arn) | Permissions boundary for the roles this module creates, or null for none. The account's apply role may require one on every role it writes. | `string` | n/a | yes |
| <a name="input_regions"></a> [regions](#input\_regions) | The account's source Regions, keyed by Region code. For each: the foundation's keys in that Region, the names of the<br/>invocation log group and of the bucket for large invocation bodies, the application inference profiles to create<br/>(keyed by profile name, each copying either a system-defined inference profile or a foundation model), and the quota<br/>increases to request, keyed by a label, each from the expected peak. | <pre>map(object({<br/>    data_key_arn               = string<br/>    logs_key_arn               = string<br/>    invocation_log_group_name  = string<br/>    invocation_log_bucket_name = string<br/>    profiles = map(object({<br/>      system_profile_id = optional(string)<br/>      model_id          = optional(string)<br/>    }))<br/>    quota_requests = optional(map(object({<br/>      service_code  = string<br/>      quota_code    = string<br/>      expected_peak = number<br/>    })), {})<br/>  }))</pre> | n/a | yes |
| <a name="input_role_path"></a> [role\_path](#input\_role\_path) | IAM path for the roles and the Deny policy this module creates. An account may put its AI roles and policies under their own path. | `string` | `"/"` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_budget_name"></a> [budget\_name](#output\_budget\_name) | Name of the account's budget |
| <a name="output_budget_stop_policy_arn"></a> [budget\_stop\_policy\_arn](#output\_budget\_stop\_policy\_arn) | ARN of the Deny policy a hard spend limit attaches, or null for a soft one |
| <a name="output_budget_stop_role_arn"></a> [budget\_stop\_role\_arn](#output\_budget\_stop\_role\_arn) | ARN of the role AWS Budgets assumes to attach the Deny, or null for a soft spend limit |
| <a name="output_inference_profile_arns"></a> [inference\_profile\_arns](#output\_inference\_profile\_arns) | ARN of each application inference profile, by Region and profile name, for the model gateway's model list and the canary |
| <a name="output_invocation_log_bucket_arns"></a> [invocation\_log\_bucket\_arns](#output\_invocation\_log\_bucket\_arns) | ARN of the bucket for large invocation bodies in each Region |
| <a name="output_invocation_log_group_arns"></a> [invocation\_log\_group\_arns](#output\_invocation\_log\_group\_arns) | ARN of the invocation log group in each Region |
| <a name="output_invocation_logging_role_arn"></a> [invocation\_logging\_role\_arn](#output\_invocation\_logging\_role\_arn) | ARN of the role Amazon Bedrock assumes to write invocation logs |
| <a name="output_quota_values"></a> [quota\_values](#output\_quota\_values) | Quota value requested for each request, by Region and label: 1.5 times the expected peak, rounded up |
<!-- END_TF_DOCS -->
