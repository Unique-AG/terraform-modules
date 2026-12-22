# aws-ai-inference

Model access in an AI services account: the models its callers may use, the quotas they need, and the account's invocation logging setting. The account's `ai` layer uses it, after the foundation and federation layers.

The module creates, in each source Region it's given:

- the **application inference profiles**, each a copy of a system-defined inference profile (such as `us.` or `global.`) or of a foundation model. The account's callers invoke models only through these profiles, and their charges show per profile;
- **quota increase requests** at `quota_headroom` times the expected peak, 1.5 by default, for Amazon Bedrock and Amazon Bedrock AgentCore quotas;
- the **model invocation logging setting**, metadata only, unless the Region's `invocation_logging` is null: each call's time, request ID, model, calling role and token counts go to the log group it's given, written with the role it's given. No data type is on, so no prompt, answer, image, embedding or video is kept.

The invocation logging setting covers every caller of Amazon Bedrock in the account and Region, so only one layer may set it. The log group and the role Amazon Bedrock writes with belong to the foundation layer. Changing a Region's `invocation_logging` to null deletes the setting this module made, which turns invocation logging off in that Region; to hand the setting to another layer, move it there first with a `removed` block that doesn't destroy it.

## Using it in a layer

- Pass each Region's invocation log group and logging role from the foundation layer, and take every profile name from the naming module.
- Pass each profile's ID from `inference_profile_ids` to the monitoring module as its `metric_model_id`.
- A quota request above the current value opens a case with AWS. A quota already at or above the request keeps its value, and lowering a request never lowers a quota. If AWS grants less than asked, or denies it, lower `expected_peak` until `quota_headroom` times it, rounded up, is no more than the granted value, such as 100 for a grant of 150 at 1.5; otherwise each apply asks again.

## Not checked before the first apply

- AWS doesn't document what Amazon Bedrock logs with every data type off, and the provider has no setting for audio data. After the first apply, check in each Region that `aws bedrock get-model-invocation-logging-configuration` shows every data type off, audio included; then make one call and check that a record arrives with `modelId`, `identity.arn` and the token counts, and without `inputBodyJson` or `outputBodyJson`. If no record arrives, metadata-only logging isn't available and the design needs another look.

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
| [aws_servicequotas_service_quota.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/servicequotas_service_quota) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_servicequotas_service_quota.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/servicequotas_service_quota) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_quota_headroom"></a> [quota\_headroom](#input\_quota\_headroom) | Factor over the expected peak at which quotas are requested, at least 1, such as 1.5 for half as much again. | `number` | `1.5` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | The account's source Regions, keyed by Region code. For each: the application inference profiles to create (keyed by<br/>profile name, each copying either a system-defined inference profile or a foundation model), the quota increases to<br/>request, keyed by a label, each from an expected peak above zero, and invocation\_logging: the log group and the role Amazon<br/>Bedrock writes with, from the foundation layer, or null for no setting from this module. Changing a Region to null<br/>deletes the setting this module made, which turns invocation logging off in that Region. | <pre>map(object({<br/>    invocation_logging = object({<br/>      log_group_name = string<br/>      role_arn       = string<br/>    })<br/>    profiles = map(object({<br/>      system_profile_id = optional(string)<br/>      model_id          = optional(string)<br/>    }))<br/>    quota_requests = optional(map(object({<br/>      service_code  = string<br/>      quota_code    = string<br/>      expected_peak = number<br/>    })), {})<br/>  }))</pre> | n/a | yes |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_inference_profile_arns"></a> [inference\_profile\_arns](#output\_inference\_profile\_arns) | ARN of each application inference profile, by Region and profile name, for the model gateway's model list and the canary |
| <a name="output_inference_profile_ids"></a> [inference\_profile\_ids](#output\_inference\_profile\_ids) | ID of each application inference profile, by Region and profile name, for the monitoring module's metric\_model\_id |
| <a name="output_quota_values"></a> [quota\_values](#output\_quota\_values) | Quota value requested for each request, by Region and label: quota\_headroom times the expected peak, rounded up |
<!-- END_TF_DOCS -->
