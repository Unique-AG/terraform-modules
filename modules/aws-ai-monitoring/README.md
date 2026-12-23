# aws-ai-monitoring

Monitoring of an AI services account. It is the account's `monitoring` layer and comes after the foundation, `ai` and gateways layers.

The module creates, in each source Region it's given:

- a **canary**: a Python function that a schedule per application inference profile runs every 5 minutes. Each run calls the profile once with a fixed request, through Converse or, for a model without it such as an embedding model, InvokeModel with the given body. It records `Success` (1 or 0) and, for a run that answers, `Latency` in milliseconds, in its own CloudWatch namespace, with the dimension `Profile`, and logs the outcome, never the request or the answer, to a log group under the logs key;
- **alarms on the canary**: Critical when `thresholds.canary_periods` runs in a row (2 by default) fail or the canary stops reporting, Warning when as many in a row answer slower than the profile's latency target;
- **alarms on Amazon Bedrock**, per profile, read under the profile's ID as `ModelId`: the server-error rate and throttling, Critical when they last `thresholds.sustained_periods` periods of 5 minutes; the 95th percentile of latency of all calls above the profile's `bedrock_latency_target_ms`, Warning. Amazon Bedrock publishes a call that fails before it knows the model without `ModelId`, so each Region with a profile also has the server-error alarm over every call. It's a share of all calls, so such failures alarm only once they pass `thresholds.bedrock_server_error_percent` of the Region's calls;
- **alarms on quotas**: Warning at 80% and Critical at 95% of the quota's current value, when usage reaches it in `thresholds.quota_datapoints_to_alarm` of the last `thresholds.quota_periods` minutes (2 of 3 by default), with usage taken as the sum per minute of the quota's metrics (per second for a quota counted per second);
- **alarms on AgentCore Web Search**, where `web_search` is set: server errors and throttles (Critical) and average latency (Warning);
- **alarms on each MCP gateway**: server errors and throttles (Critical), and requests rejected by the authorizer or as invalid above `thresholds.gateway_rejections` in 5 minutes (Warning);
- where `data_events` is set, a **trail of the AgentCore data events**, every call to the MCP gateways and every authenticated call to Web Search, with its caller, to the central store in that Region, with log file validation.

Periods in a row leave out periods without data. Amazon Bedrock appears to publish error counts only for periods with an error, and if throttles work the same way, a busy period without a throttle has no data either. So with the default of 3 periods, three throttled periods within about 25 minutes can raise the throttle alarm, whatever the traffic between them.

Every alarm goes to its Region's alert topic, and its description starts with its severity. A Critical alarm also tells the topic when it's back to OK; a Warning notifies only when it fires. Once for the account:

- the **canary's role**, the account's second named invoker of models besides the gateway role. It may invoke only the watched profiles, and the models behind them only through those profiles, and the account's default Bedrock project in any Region, which Amazon Bedrock also authorises for every call and a profile can route to another Region; write metrics only to its namespace; and write only to the canary log groups;
- the **dashboard**: for each Region, its alarms, the canary, Amazon Bedrock calls, errors, throttles, latency and tokens per profile, the errors of all calls, each watched quota against its value, Web Search and the MCP gateways;
- when `slack` is set, the **Slack channel** for every Region's alert topic, through Amazon Q Developer in chat applications, with its role. One policy is both the role's permissions and the channel's guardrail: alarm reads and charts only. Channel members must authorise themselves, and the channel logs errors only.

## Using it in a layer

- Pass each Region's alert topic and logs key from the foundation layer, the profiles' ARNs and IDs from the `ai` layer (`aws-ai-inference` outputs both, the IDs from `1.0.0-rc.3`), and the gateway ARNs from the gateways layer. Take every name from the naming module.
- If the account has a hard spend limit, exempt the canary's role (`canary_role_arn`) from it, so the canary keeps testing while the limit holds. The landing zone that creates the account sets the limit, so the exemption goes there, not in this layer.
- Name in the layer's README who answers a Critical alarm, and how. The module only sends to the alert topic, and Slack doesn't page anyone: for a response at night, subscribe a paging service to the topic.
- List as quotas the Amazon Bedrock token and request quotas of each profile's model and the AgentCore quotas, each with the metrics whose sum per minute is its usage, such as `EstimatedTPMQuotaUsage` for a tokens-per-minute quota or `Invocations` for a requests-per-minute one. `EstimatedTPMQuotaUsage` counts completed requests, not the reservation for `max_tokens` that throttling counts, so usage can read below what throttles; the throttle alarm covers that. A quota raised later moves its thresholds at the next apply.
- Set `data_events` where an organisation trail records management events in every Region; this trail adds the AgentCore data events. The store's bucket policy and key must accept trails from the account's organisation. This module doesn't change them. The trail sits in the account it records, so have an organisation policy deny `cloudtrail:StopLogging` and `cloudtrail:DeleteTrail` on it to every role, and `cloudtrail:UpdateTrail` and `cloudtrail:PutEventSelectors` to every role but the layer's apply role, which needs the last one to create the trail. That role can then still change what the trail records, and the organisation trail records that change. Terraform can't remove or replace the trail while the policy denies deleting it, so before you take out `data_events`, have the policy's owner allow it for this trail, and check afterwards that the trail is gone.
- Set `slack` only once a person has authorised the Slack workspace in the account, once, in the console. Until then the channel can't be created.
- The account's apply role must be allowed to write the canary and Slack roles and the Slack policy, to pass the canary role to Lambda and the Slack role to Amazon Q Developer (`iam:PassedToService` `chatbot.amazonaws.com`), to create the trail and the Slack configuration, and to set the permissions boundary if the account requires one. That boundary must allow the canary's `bedrock:InvokeModel`, `cloudwatch:PutMetricData`, `logs:CreateLogStream` and `logs:PutLogEvents`, and the Slack role's `cloudwatch:DescribeAlarms`, `cloudwatch:GetMetricData` and `cloudwatch:GetMetricWidgetImage`.
- Terraform won't destroy a canary log group, so the plan stops with "Instance cannot be destroyed" when you remove a Region, remove a Region's last profile or change its `name_prefix`. To go ahead, take the log group out of state, which keeps it and its logs: `terraform state rm 'module.<name>.aws_cloudwatch_log_group.canary["<region>"]'`. A `removed` block can't do this, because it takes no instance key and the module still declares the resource. If the Region or the old `name_prefix` comes back, import the log group first, because its name is still taken.
- If you remove the whole module block, nothing stops the plan, and the log groups are deleted with their logs. To keep them, add a `removed` block for `module.<name>.aws_cloudwatch_log_group.canary` with `destroy = false` in the same change.
- The canary's package is built at plan under the root module's `.terraform/build`, so plan and apply in the same working directory.
- The canary's unit tests run with `python3 -m unittest discover -s canary`, without the AWS SDK.

## Not checked before the first apply

- The Bedrock alarms and the dashboard read an application inference profile's metrics under its ID as `ModelId`. AWS documents that only for system-defined profiles; a test account showed it for an application profile in December 2026. Check after the first calls that the series exists; without it, the per-profile alarms stay OK. If the series has another `ModelId`, pass that as `metric_model_id`.
- Web Search's metric names (`SystemErrors`, `Throttles`, `Latency`) and its `Operation` value (`InvokeWebSearch`) follow the other AgentCore tools. AWS doesn't document the dimension sets it publishes them under, so the alarms sum every series of the operation; if a call is counted under more than one set, the counts run high. Check the series after the first calls.
- The gateway alarms and the dashboard's gateway row read each gateway's metrics under `Resource` alone, as AWS's alarm example for gateways does. AWS doesn't list the dimension sets it publishes gateway metrics under, so check after the first calls that such a series exists; without it, those alarms stay OK.
- The Slack channel's role trusts `chatbot.amazonaws.com` without `aws:SourceAccount` or `aws:SourceArn` (AWS-STANDARD.md, IAC-05): AWS doesn't document that Amazon Q Developer in chat applications sends them, and if it does not, a condition on them would stop the channel. The controls AWS does document are in place: the guardrail allows alarm reads and charts only, and members authorise themselves.

## Scanner exceptions

Each is written at the resource, with `#checkov:skip` or `#trivy:ignore`, and needs the approval of a code owner who isn't the author (AWS-STANDARD.md, Exceptions).

| Rule | Resources | Reason | Compensating control | Revisit |
|---|---|---|---|---|
| `CKV_AWS_338` (log groups keep a year) | `aws_cloudwatch_log_group.canary` | The canary's logs are application logs, kept 90 days by default. They hold only each run's outcome. | Retention is set in code; CloudWatch keeps the canary's metrics, at lower resolution, for 15 months. | When the period for application logs changes. |
| `CKV_AWS_50`, Trivy `AVD-AWS-0066` (tracing) | `aws_lambda_function.canary` | Each run makes one call, and its metrics and log line already record the outcome and the latency. Tracing would add a service the account doesn't otherwise use. | `Success` and `Latency` per run; a Critical alarm when two runs fail or the canary stops reporting. | If the account starts using tracing. |
| `CKV_AWS_115` (reserved concurrency) | `aws_lambda_function.canary` | A new account's concurrency can be as low as 10, and Lambda refuses a reservation that leaves fewer than 10 unreserved. | Only the profiles' schedules invoke the function: one run per profile every 5 minutes. | If anything else invokes the function. |
| `CKV_AWS_116` (dead-letter queue) | `aws_lambda_function.canary` | A failed run isn't retried or kept: the next one comes 5 minutes later. | A run that doesn't report counts as a failure in the Critical alarm. | If a run's input must be kept after a failure. |
| `CKV_AWS_117` (in a VPC) | `aws_lambda_function.canary` | The account has no VPC. The canary calls the public Amazon Bedrock endpoint, as the installation does, but doesn't cover the installation's federation, source IP condition, network egress or streaming: these can break while every alarm here stays OK, as only the server errors and throttles Amazon Bedrock counts would show. Only a probe from the installation covers them. | The role may call only the watched profiles and the account's default Bedrock project, under the account's permissions boundary. | If the account gets a VPC with Amazon Bedrock endpoints. |
| `CKV_AWS_272` (code signing) | `aws_lambda_function.canary` | The code is this module's source, packaged at plan and reviewed with the module. | The function changes only through the layer's reviewed plan and apply. | If the canary's code comes from outside the module. |
| `CKV_AWS_67`, Trivy `AVD-AWS-0014` (trail in every Region) | `aws_cloudtrail.data_events` | Each trail records the data events of its own Region, one trail per source Region. | The caller's organisation trail records management events in every Region, as "Using it in a layer" asks. | If data events are needed from other Regions. |
| `CKV_AWS_252` (delivery notifications) | `aws_cloudtrail.data_events` | Nothing consumes a notification of each delivered file. | Log file validation delivers digest files, with which `aws cloudtrail validate-logs` proves each delivered file complete and unchanged. | If a consumer of deliveries is added. |
| `CKV2_AWS_10`, Trivy `AVD-AWS-0162` (copy in CloudWatch Logs) | `aws_cloudtrail.data_events` | The data events are kept in the central store for audit and investigation; nothing alarms on them in the account. | The gateways' and Web Search's metrics, with their alarms, cover operations. | If an alarm on data events is needed. |

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.12 |
| <a name="requirement_archive"></a> [archive](#requirement\_archive) | ~> 2.7 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.0 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_archive"></a> [archive](#provider\_archive) | ~> 2.7 |
| <a name="provider_aws"></a> [aws](#provider\_aws) | ~> 6.0 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [aws_chatbot_slack_channel_configuration.alerts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/chatbot_slack_channel_configuration) | resource |
| [aws_cloudtrail.data_events](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudtrail) | resource |
| [aws_cloudwatch_dashboard.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_dashboard) | resource |
| [aws_cloudwatch_event_rule.canary](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_rule) | resource |
| [aws_cloudwatch_event_target.canary](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_target) | resource |
| [aws_cloudwatch_log_group.canary](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_cloudwatch_metric_alarm.bedrock_latency](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.bedrock_server_errors](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.bedrock_throttles](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.canary_failing](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.canary_slow](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.gateway](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.quota](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.web_search](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_iam_policy.slack](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_policy) | resource |
| [aws_iam_role.canary](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.slack](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.canary](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy_attachment.slack](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_lambda_function.canary](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lambda_function) | resource |
| [aws_lambda_function_event_invoke_config.canary](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lambda_function_event_invoke_config) | resource |
| [aws_lambda_permission.canary](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lambda_permission) | resource |
| [archive_file.canary](https://registry.terraform.io/providers/hashicorp/archive/latest/docs/data-sources/file) | data source |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_servicequotas_service_quota.watched](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/servicequotas_service_quota) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_canary"></a> [canary](#input\_canary) | The canary's role, the second named invoker of the account's models; the CloudWatch namespace its metrics go<br/>to; and how long its log groups keep the outcome of each run (90 days, the period for application logs, by default). | <pre>object({<br/>    role_name         = string<br/>    metric_namespace  = optional(string, "AIServices/Canary")<br/>    retention_in_days = optional(number, 90)<br/>  })</pre> | n/a | yes |
| <a name="input_dashboard_name"></a> [dashboard\_name](#input\_dashboard\_name) | Name of the account's CloudWatch dashboard, which the operators read through their read-only access. | `string` | n/a | yes |
| <a name="input_permissions_boundary_arn"></a> [permissions\_boundary\_arn](#input\_permissions\_boundary\_arn) | Permissions boundary for the roles, or null for none. The account's apply role may require one on every role it writes. | `string` | n/a | yes |
| <a name="input_regions"></a> [regions](#input\_regions) | What to watch in each source Region, keyed by Region. Every short name, and name\_prefix, is lowercase letters and<br/>digits in groups joined by single hyphens.<br/>- name\_prefix, at most 50 characters, starts the names of the Region's canary, schedules and alarms.<br/>- alert\_topic\_arn and logs\_key\_arn are the foundation's topic and logs key in that Region.<br/>- profiles are the ai layer's application inference profiles, keyed by a short name that keeps<br/>  name\_prefix-canary-name within 64 characters. Each gets a canary every 5 minutes and Bedrock alarms.<br/>  metric\_model\_id is the ModelId under which Amazon Bedrock publishes the profile's metrics: the profile's ID.<br/>  request\_body, if set, is the InvokeModel body, as JSON, the canary sends, for a model without Converse such as an<br/>  embedding model; otherwise the canary sends a fixed prompt through Converse.<br/>  latency\_target\_ms, a whole number of at least 1, is the latency above which the canary's alarm warns; a call<br/>  without an answer for 30 seconds fails instead. The canary asks for a short answer, so bedrock\_latency\_target\_ms<br/>  can set a higher one for the Bedrock latency alarm, which covers every call to the profile (default:<br/>  latency\_target\_ms).<br/>- quotas are watched at 80% (Warning) and 95% (Critical) of their current value: the service and quota code, the<br/>  unit the quota counts per (minute or second), and the metrics whose sum per minute is its usage: one to ten, as<br/>  an alarm sums at most ten.<br/>- gateways are the MCP gateways' ARNs, keyed by a short name.<br/>- web\_search turns on the alarms on Web Search calls, with the latency, a whole number of at least 1, above which<br/>  they warn.<br/>- data\_events, if set, is the trail of the Region's AgentCore data events to the central store in that Region: the<br/>  trail's name, the store's bucket and the store key's ARN, not an alias. | <pre>map(object({<br/>    name_prefix     = string<br/>    alert_topic_arn = string<br/>    logs_key_arn    = string<br/>    profiles = optional(map(object({<br/>      arn                       = string<br/>      metric_model_id           = string<br/>      request_body              = optional(string)<br/>      latency_target_ms         = number<br/>      bedrock_latency_target_ms = optional(number)<br/>    })), {})<br/>    quotas = optional(map(object({<br/>      service_code = string<br/>      quota_code   = string<br/>      per          = optional(string, "minute")<br/>      usage = list(object({<br/>        namespace   = string<br/>        metric_name = string<br/>        dimensions  = map(string)<br/>      }))<br/>    })), {})<br/>    gateways = optional(map(string), {})<br/>    web_search = optional(object({<br/>      latency_target_ms = number<br/>    }))<br/>    data_events = optional(object({<br/>      trail_name  = string<br/>      bucket_name = string<br/>      kms_key_arn = string<br/>    }))<br/>  }))</pre> | n/a | yes |
| <a name="input_role_path"></a> [role\_path](#input\_role\_path) | IAM path for the roles and the policy this module creates. An account may put its AI roles and policies under their own path. | `string` | `"/"` | no |
| <a name="input_slack"></a> [slack](#input\_slack) | The Slack channel the alert topics post to, through Amazon Q Developer in chat applications, or null for none until<br/>a person has authorised the Slack workspace in the account. Names the configuration, its role, and the policy that is<br/>both the role's permissions and the channel's guardrail (alarm reads and charts only). region is where the<br/>configuration's control plane runs, one of us-east-2, us-west-2, ap-southeast-1 and eu-west-1; it takes topics<br/>from every Region. | <pre>object({<br/>    configuration_name = string<br/>    team_id            = string<br/>    channel_id         = string<br/>    role_name          = string<br/>    policy_name        = string<br/>    region             = optional(string, "eu-west-1")<br/>  })</pre> | `null` | no |
| <a name="input_thresholds"></a> [thresholds](#input\_thresholds) | Alarm thresholds, besides each profile's latency targets and the quotas' fixed 80% and 95%: the Bedrock server-error<br/>rate in percent (Critical); how many 5-minute periods in a row, leaving out periods without data, an error or<br/>throttling must last to count as sustained; how many canary runs in a row must fail or answer slowly; how many<br/>1-minute periods a quota alarm looks at, and in how many of them usage must reach the level; the AgentCore server<br/>errors or throttles per 5 minutes that count (Critical); and the requests per 5 minutes a gateway may reject, at its<br/>authorizer or as invalid, before it warns. Each number of periods is a whole number from 1 to 12,<br/>quota\_datapoints\_to\_alarm is at most quota\_periods, and the two AgentCore counts are at least 1. | <pre>object({<br/>    bedrock_server_error_percent = optional(number, 5)<br/>    sustained_periods            = optional(number, 3)<br/>    canary_periods               = optional(number, 2)<br/>    quota_periods                = optional(number, 3)<br/>    quota_datapoints_to_alarm    = optional(number, 2)<br/>    agentcore_errors             = optional(number, 1)<br/>    gateway_rejections           = optional(number, 50)<br/>  })</pre> | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_alarm_arns"></a> [alarm\_arns](#output\_alarm\_arns) | ARN of every alarm, by Region |
| <a name="output_canary_function_arns"></a> [canary\_function\_arns](#output\_canary\_function\_arns) | ARN of the canary function in each Region that has profiles |
| <a name="output_canary_role_arn"></a> [canary\_role\_arn](#output\_canary\_role\_arn) | ARN of the canary's role, the account's second named invoker of models, to exempt from any hard spend limit |
| <a name="output_dashboard_arn"></a> [dashboard\_arn](#output\_dashboard\_arn) | ARN of the account's dashboard |
| <a name="output_data_event_trail_arns"></a> [data\_event\_trail\_arns](#output\_data\_event\_trail\_arns) | ARN of the AgentCore data event trail in each Region where data\_events is set |
| <a name="output_slack_channel_configuration_arn"></a> [slack\_channel\_configuration\_arn](#output\_slack\_channel\_configuration\_arn) | ARN of the Slack channel configuration, or null without a Slack channel |
| <a name="output_slack_role_arn"></a> [slack\_role\_arn](#output\_slack\_role\_arn) | ARN of the Slack channel's role, or null without a Slack channel |
<!-- END_TF_DOCS -->
