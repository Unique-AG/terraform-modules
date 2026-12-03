# aws-ai-federation

Federation for an installation that runs outside AWS and calls AWS AI services in its own AI services account. The installation's workloads sign in with their Kubernetes service account tokens, so the installation holds no AWS key.

The module creates:

- an IAM OIDC provider for the caller's cluster, with the issuer exactly as the cluster reports it (an AKS issuer ends in a slash);
- the **gateway role**, which the model gateway (LiteLLM) assumes. It may invoke this account's application inference profiles in the source Regions, and the models behind them only through those profiles;
- the **search role**, which the search proxy assumes. It may call only AgentCore Web Search (`bedrock-agentcore:InvokeWebSearch` on the `web-search.v1` tool) in the Regions it's given.

Both roles trust only `sts:AssumeRoleWithWebIdentity` from the cluster's provider, with audience `sts.amazonaws.com`, the exact service account as subject, and `aws:SourceIp` among the installation's egress addresses. Each role's policy also denies every action from outside those addresses, unless an AWS service makes the call on the role's behalf.

## Using it in a layer

- Take the role names from the naming module, for example `"${module.naming.iam_role_prefix}-ai-gateway"`. The account's Atlantis apply role must be allowed to write the provider and both roles, and to set the permissions boundary if the account requires one.
- To keep the roles apart from the account's other roles, put them under their own path with `role_path`, for example `/ai/`. Their ARNs then read `role/ai/<name>`, and the apply role's permissions must name them so.
- Pass the outputs `gateway_role_arn` and `search_role_arn` to the installation, as the workloads' `AWS_ROLE_ARN`.
- A hard spend limit attaches a Deny to these roles through an AWS Budgets action. The module keeps each role's permissions in one inline policy and never manages attached policies exclusively, so the Deny stays until the budget lifts it. Don't add an exclusive attachment resource for these roles in the calling layer.

## Not checked before the first apply

How Amazon Bedrock authorises an application inference profile that copies a system-defined cross-Region profile is documented only in part. The gateway role allows the system profile and the models only with `bedrock:InferenceProfileArn` naming one of the account's application profiles. The account's canary is the first caller, so it shows whether that holds.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | ~> 1.10 |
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
| [aws_iam_openid_connect_provider.cluster](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_openid_connect_provider) | resource |
| [aws_iam_role.gateway](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.search](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.gateway](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy.search](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_gateway"></a> [gateway](#input\_gateway) | The gateway role the model gateway (LiteLLM) assumes: its name, the Kubernetes service account as namespace:name, and the source Regions whose application inference profiles it may invoke. | <pre>object({<br/>    role_name       = string<br/>    service_account = string<br/>    source_regions  = list(string)<br/>  })</pre> | n/a | yes |
| <a name="input_oidc_issuer_url"></a> [oidc\_issuer\_url](#input\_oidc\_issuer\_url) | OIDC issuer of the caller's Kubernetes cluster, exactly as the cluster reports it (an AKS issuer ends in a slash). STS matches it against the token's iss claim. | `string` | n/a | yes |
| <a name="input_permissions_boundary_arn"></a> [permissions\_boundary\_arn](#input\_permissions\_boundary\_arn) | Permissions boundary for both roles, or null for none. The account's apply role may require one on every role it writes. | `string` | n/a | yes |
| <a name="input_role_path"></a> [role\_path](#input\_role\_path) | IAM path for both roles. An account may put its AI roles under their own path, apart from its other roles. | `string` | `"/"` | no |
| <a name="input_search"></a> [search](#input\_search) | The search role the search proxy assumes to call AgentCore Web Search: its name, the Kubernetes service account as namespace:name, and the Regions it may search in. | <pre>object({<br/>    role_name       = string<br/>    service_account = string<br/>    regions         = list(string)<br/>  })</pre> | n/a | yes |
| <a name="input_source_ip_cidrs"></a> [source\_ip\_cidrs](#input\_source\_ip\_cidrs) | Egress addresses of the caller's installation, as CIDR blocks. Both roles are assumed and used only from these addresses. | `list(string)` | n/a | yes |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_gateway_role_arn"></a> [gateway\_role\_arn](#output\_gateway\_role\_arn) | ARN of the gateway role, for the model gateway's AWS\_ROLE\_ARN |
| <a name="output_gateway_role_name"></a> [gateway\_role\_name](#output\_gateway\_role\_name) | Name of the gateway role, for a Budgets action that attaches a Deny to it |
| <a name="output_oidc_issuer"></a> [oidc\_issuer](#output\_oidc\_issuer) | The issuer as IAM keys its claims (without the scheme), for condition keys such as <issuer>:sub |
| <a name="output_oidc_provider_arn"></a> [oidc\_provider\_arn](#output\_oidc\_provider\_arn) | ARN of the IAM OIDC provider for the caller's cluster |
| <a name="output_search_role_arn"></a> [search\_role\_arn](#output\_search\_role\_arn) | ARN of the search role, for the search proxy's AWS\_ROLE\_ARN |
| <a name="output_search_role_name"></a> [search\_role\_name](#output\_search\_role\_name) | Name of the search role, for a Budgets action that attaches a Deny to it |
<!-- END_TF_DOCS -->
