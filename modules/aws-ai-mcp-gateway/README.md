# aws-ai-mcp-gateway

The MCP gateway of an AI services account: an Amazon Bedrock AgentCore gateway through which MCP Hub, in an installation outside AWS, gives the installation's users the approved tools. It is the account's `gateways` layer.

MCP Hub calls the gateway with the user's token from the installation's Zitadel. The gateway's JWT authorizer reads Zitadel's discovery document and accepts only tokens for the allowed clients (MCP Hub's), and for the allowed audiences when they're given. The installation holds no AWS credential for the gateway, so its controls are the authorizer and the approved targets, and the rate limits cap the load.

The module creates:

- the **gateway**, encrypted with the foundation's data key;
- a **target** for each approved tool. Today the module authorises only the AgentCore Web Search connector (`web-search`); a new kind of tool is a new release of this module, once the tool is approved;
- the gateway's **service role**, which AgentCore assumes for this gateway only. It may invoke the gateway, call each target's service (Web Search on the AWS tool in the gateway's Region), and use the data key only through AgentCore and only for this gateway. Its permissions are in one inline policy;
- **rate limits**, below the AWS quotas: requests per minute, and connections, which count the requests started each second plus those still in flight, for each target, and for each user by the token's `sub` claim, each user with their own bucket. Rate limits fail open, as AWS documents, so they cap load rather than access.

The gateway has no application logs: AgentCore writes request and response bodies into them, and the account keeps no content. Its metrics cover it, and so do the CloudTrail data events of its calls where a trail records them; CloudTrail redacts their arguments and results.

## Using it in a layer

- The gateway sits in the provider's Region, which must offer each target, such as Web Search. Configure the `awscc` provider for the same Region: the rate limits exist only through Cloud Control.
- Pass the data key from the foundation layer in that Region, and take every name from the naming module. The gateway's name is lowercase, as AWS derives the gateway's ID from it.
- Put the Zitadel issuer only in the account's variables file. It may hold a client's domain, so keep it out of names, tags and descriptions.
- Give `gateway_url` to MCP Hub's server entry and to node-chat's `MCP_ALLOWED_ENDPOINTS`.
- For a record of each call, have a trail record the data events of `AWS::BedrockAgentCore::Gateway` with an advanced event selector. A trail that records only management events has none.
- The account's Atlantis apply role must be allowed to write the service role and to set the permissions boundary if the account requires one. The account's boundary must allow the service role's actions: `bedrock-agentcore:InvokeGateway`, `bedrock-agentcore:InvokeWebSearch`, and `kms:DescribeKey`, `kms:Decrypt`, `kms:GenerateDataKey` and `kms:CreateGrant`.

## Not checked before the first apply

- Whether Zitadel's access tokens for MCP Hub's client are JWTs that carry the `client_id` claim the authorizer checks, and whether MCP Hub's OAuth discovery completes against the gateway. The first test shows it.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.12 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.63 |
| <a name="requirement_awscc"></a> [awscc](#requirement\_awscc) | ~> 1.97 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_aws"></a> [aws](#provider\_aws) | ~> 6.63 |
| <a name="provider_awscc"></a> [awscc](#provider\_awscc) | ~> 1.97 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [aws_bedrockagentcore_gateway.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/bedrockagentcore_gateway) | resource |
| [aws_bedrockagentcore_gateway_target.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/bedrockagentcore_gateway_target) | resource |
| [aws_iam_role.service](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.service](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [awscc_bedrockagentcore_gateway_rate_limit.per_target](https://registry.terraform.io/providers/hashicorp/awscc/latest/docs/resources/bedrockagentcore_gateway_rate_limit) | resource |
| [awscc_bedrockagentcore_gateway_rate_limit.per_user](https://registry.terraform.io/providers/hashicorp/awscc/latest/docs/resources/bedrockagentcore_gateway_rate_limit) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_authorizer"></a> [authorizer](#input\_authorizer) | The installation's Zitadel, which signs its users' tokens: the issuer URL exactly as the tokens carry it, the OAuth<br/>client IDs allowed to call (MCP Hub's), and optionally the audiences a token must carry. | <pre>object({<br/>    issuer_url        = string<br/>    allowed_clients   = list(string)<br/>    allowed_audiences = optional(list(string), [])<br/>  })</pre> | n/a | yes |
| <a name="input_data_key_arn"></a> [data\_key\_arn](#input\_data\_key\_arn) | ARN of the foundation's data key in the gateway's Region, which encrypts the gateway. | `string` | n/a | yes |
| <a name="input_name"></a> [name](#input\_name) | Name of the gateway: at most 48 letters or digits, as AWS allows. AWS derives the gateway's ID from it, so it's lowercase. | `string` | n/a | yes |
| <a name="input_permissions_boundary_arn"></a> [permissions\_boundary\_arn](#input\_permissions\_boundary\_arn) | Permissions boundary for the service role, or null for none. The account's apply role may require one on every role it writes. | `string` | n/a | yes |
| <a name="input_rate_limits"></a> [rate\_limits](#input\_rate\_limits) | The gateway's own limits, below the AWS quotas: requests per minute, and connections, which count the requests started<br/>each second plus those still in flight, for each target (every target must be listed), and for each user, by the token's<br/>sub claim. A rate of 0 blocks the target, or every user. | <pre>object({<br/>    per_target = map(object({<br/>      requests_per_minute    = number<br/>      connections_per_second = number<br/>    }))<br/>    per_user = object({<br/>      requests_per_minute    = number<br/>      connections_per_second = number<br/>    })<br/>  })</pre> | n/a | yes |
| <a name="input_role_path"></a> [role\_path](#input\_role\_path) | IAM path for the service role. An account may put its AI roles under their own path. | `string` | `"/"` | no |
| <a name="input_service_role_name"></a> [service\_role\_name](#input\_service\_role\_name) | Name of the gateway's service role, which calls the targets. | `string` | n/a | yes |
| <a name="input_targets"></a> [targets](#input\_targets) | The gateway's tools, keyed by target name. Each is a connector this module can authorise, from the approved tool list:<br/>today only web-search (AgentCore Web Search). parameter\_values is the connector configuration's JSON, such as a<br/>domain list; version pins the connector's version. | <pre>map(object({<br/>    connector_id       = string<br/>    configuration_name = string<br/>    parameter_values   = optional(string, "{}")<br/>    version            = optional(string)<br/>  }))</pre> | n/a | yes |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_gateway_arn"></a> [gateway\_arn](#output\_gateway\_arn) | ARN of the MCP gateway |
| <a name="output_gateway_id"></a> [gateway\_id](#output\_gateway\_id) | ID of the MCP gateway, for its metrics and alarms |
| <a name="output_gateway_url"></a> [gateway\_url](#output\_gateway\_url) | URL of the MCP gateway, for MCP Hub's server entry and node-chat's MCP\_ALLOWED\_ENDPOINTS |
| <a name="output_service_role_arn"></a> [service\_role\_arn](#output\_service\_role\_arn) | ARN of the gateway's service role |
| <a name="output_service_role_name"></a> [service\_role\_name](#output\_service\_role\_name) | Name of the gateway's service role |
| <a name="output_target_ids"></a> [target\_ids](#output\_target\_ids) | ID of each target, by target name |
<!-- END_TF_DOCS -->
