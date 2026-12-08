mock_provider "aws" {
  override_during = plan

  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }

  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }

  mock_data "aws_region" {
    defaults = { region = "us-east-1" }
  }

  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/iam-ac-demo-prod-use1-ai-mcp-gateway" }
  }

  mock_resource "aws_bedrockagentcore_gateway" {
    defaults = {
      gateway_arn = "arn:aws:bedrock-agentcore:us-east-1:123456789012:gateway/ac-demo-prod-use1-ai-mcp-abcdefghij"
      gateway_id  = "ac-demo-prod-use1-ai-mcp-abcdefghij"
    }
  }

  mock_resource "aws_cloudwatch_log_group" {
    defaults = { arn = "arn:aws:logs:us-east-1:123456789012:log-group:/aws/vendedlogs/bedrock-agentcore/gateway/APPLICATION_LOGS/ac-demo-prod-use1-ai-mcp" }
  }
}

mock_provider "awscc" {
  override_during = plan
}

variables {
  name         = "ac-demo-prod-use1-ai-mcp"
  data_key_arn = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"
  authorizer = {
    issuer_url      = "https://id.example.com/"
    allowed_clients = ["000000000000000001"]
  }
  targets = {
    web-search = { connector_id = "web-search", configuration_name = "WebSearch" }
  }
  rate_limits = {
    per_target = {
      web-search = { requests_per_minute = 600, connections_per_second = 10 }
    }
    per_user = { requests_per_minute = 30, connections_per_second = 2 }
  }
  service_role_name        = "iam-ac-demo-prod-use1-ai-mcp-gateway"
  permissions_boundary_arn = null
  logs = {
    log_group_name = "/aws/vendedlogs/bedrock-agentcore/gateway/APPLICATION_LOGS/ac-demo-prod-use1-ai-mcp"
    logs_key_arn   = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
    delivery_name  = "ac-demo-prod-use1-ai-mcp-logs"
  }
}

run "gateway_checks_the_installations_tokens_and_is_encrypted" {
  command = plan

  assert {
    condition = (
      aws_bedrockagentcore_gateway.this.protocol_type == "MCP" &&
      aws_bedrockagentcore_gateway.this.authorizer_type == "CUSTOM_JWT" &&
      aws_bedrockagentcore_gateway.this.kms_key_arn == var.data_key_arn
    )
    error_message = "The gateway should speak MCP, check JWTs and be encrypted with the data key."
  }

  assert {
    condition = (
      aws_bedrockagentcore_gateway.this.authorizer_configuration[0].custom_jwt_authorizer[0].discovery_url == "https://id.example.com/.well-known/openid-configuration" &&
      aws_bedrockagentcore_gateway.this.authorizer_configuration[0].custom_jwt_authorizer[0].allowed_clients == toset(["000000000000000001"]) &&
      aws_bedrockagentcore_gateway.this.authorizer_configuration[0].custom_jwt_authorizer[0].allowed_audience == null
    )
    error_message = "The authorizer should read the issuer's discovery document and allow only the given clients."
  }

  assert {
    condition     = !strcontains(aws_bedrockagentcore_gateway.this.description, "example.com") && !strcontains(aws_iam_role.service.description, "example.com")
    error_message = "No description should carry the issuer, which may hold a client's domain."
  }
}

run "audiences_when_given" {
  command = plan

  variables {
    authorizer = {
      issuer_url        = "https://id.example.com"
      allowed_clients   = ["000000000000000001"]
      allowed_audiences = ["000000000000000002"]
    }
  }

  assert {
    condition     = aws_bedrockagentcore_gateway.this.authorizer_configuration[0].custom_jwt_authorizer[0].allowed_audience == toset(["000000000000000002"])
    error_message = "The authorizer should require the given audiences."
  }
}

run "service_role_trusts_only_this_gateway" {
  command = plan

  assert {
    condition = (
      jsondecode(aws_iam_role.service.assume_role_policy).Statement[0].Principal.Service == "bedrock-agentcore.amazonaws.com" &&
      jsondecode(aws_iam_role.service.assume_role_policy).Statement[0].Condition.StringEquals["aws:SourceAccount"] == "123456789012" &&
      jsondecode(aws_iam_role.service.assume_role_policy).Statement[0].Condition.ArnLike["aws:SourceArn"] == "arn:aws:bedrock-agentcore:us-east-1:123456789012:gateway/ac-demo-prod-use1-ai-mcp-??????????"
    )
    error_message = "The service role should trust only AgentCore acting for this gateway."
  }
}

run "service_role_calls_only_the_approved_tools_and_the_data_key" {
  command = plan

  assert {
    condition     = [for s in jsondecode(aws_iam_role_policy.service.policy).Statement : s.Sid] == ["InvokeThisGateway", "CallWebSearch", "DescribeTheDataKey", "UseTheDataKeyForThisGateway", "GrantTheDataKeyForThisGateway"]
    error_message = "The service role should invoke its gateway, call Web Search and use the data key, and nothing else."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_iam_role_policy.service.policy).Statement : s
      if s.Sid == "CallWebSearch" && s.Action == "bedrock-agentcore:InvokeWebSearch" && s.Resource == "arn:aws:bedrock-agentcore:us-east-1:aws:tool/web-search.v1"
    ]) != null
    error_message = "Web Search should be allowed only on the AWS tool in the gateway's Region."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role_policy.service.policy).Statement :
      s.Resource == var.data_key_arn && s.Condition.StringEquals["kms:ViaService"] == "bedrock-agentcore.us-east-1.amazonaws.com"
      if startswith(s.Sid, "DescribeTheDataKey") || strcontains(s.Sid, "TheDataKeyForThisGateway")
    ])
    error_message = "The data key should be usable only through AgentCore in this Region."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_iam_role_policy.service.policy).Statement : s
      if s.Sid == "GrantTheDataKeyForThisGateway"
      && s.Condition.StringEquals["kms:GrantConstraintType"] == "EncryptionContextSubset"
      && s.Condition["ForAllValues:StringEquals"]["kms:GrantOperations"] == ["Decrypt", "GenerateDataKey"]
      && s.Condition.StringLike["kms:EncryptionContext:aws:bedrock-agentcore-gateway:arn"] == "arn:aws:bedrock-agentcore:us-east-1:123456789012:gateway/ac-demo-prod-use1-ai-mcp-??????????"
    ]) != null
    error_message = "Grants on the data key should be only for this gateway and only for Decrypt and GenerateDataKey."
  }
}

run "web_search_target_uses_the_gateway_role" {
  command = plan

  assert {
    condition = (
      aws_bedrockagentcore_gateway_target.this["web-search"].name == "web-search" &&
      aws_bedrockagentcore_gateway_target.this["web-search"].target_configuration[0].mcp[0].connector[0].source[0].connector_id == "web-search" &&
      aws_bedrockagentcore_gateway_target.this["web-search"].target_configuration[0].mcp[0].connector[0].configuration[0].name == "WebSearch" &&
      aws_bedrockagentcore_gateway_target.this["web-search"].target_configuration[0].mcp[0].connector[0].configuration[0].parameter_values == "{}" &&
      length(aws_bedrockagentcore_gateway_target.this["web-search"].credential_provider_configuration[0].gateway_iam_role) == 1
    )
    error_message = "The Web Search target should use the connector with its configuration and the gateway's role."
  }
}

run "rate_limits_per_target_and_per_user" {
  command = plan

  assert {
    condition = (
      awscc_bedrockagentcore_gateway_rate_limit.per_target.dimension_keys == tolist(["targetName"]) &&
      awscc_bedrockagentcore_gateway_rate_limit.per_target.entries[0].dimensions == tomap({ targetName = "web-search" }) &&
      awscc_bedrockagentcore_gateway_rate_limit.per_target.entries[0].requests[0].rate == 600 &&
      awscc_bedrockagentcore_gateway_rate_limit.per_target.entries[0].requests[0].period == "minute" &&
      awscc_bedrockagentcore_gateway_rate_limit.per_target.entries[0].connections[0].rate == 10 &&
      awscc_bedrockagentcore_gateway_rate_limit.per_target.entries[0].connections[0].period == "second"
    )
    error_message = "Each target should get its requests per minute and connections per second."
  }

  assert {
    condition = (
      awscc_bedrockagentcore_gateway_rate_limit.per_user.dimension_keys == tolist(["$.context.jwt.sub"]) &&
      awscc_bedrockagentcore_gateway_rate_limit.per_user.entries[0].dimensions == tomap({ "$.context.jwt.sub" = "*" }) &&
      awscc_bedrockagentcore_gateway_rate_limit.per_user.entries[0].requests[0].rate == 30 &&
      awscc_bedrockagentcore_gateway_rate_limit.per_user.entries[0].connections[0].rate == 2
    )
    error_message = "Each user, by the token's sub claim, should get the per-user rates."
  }

  assert {
    condition     = awscc_bedrockagentcore_gateway_rate_limit.per_target.gateway_identifier == "ac-demo-prod-use1-ai-mcp-abcdefghij" && awscc_bedrockagentcore_gateway_rate_limit.per_user.gateway_identifier == "ac-demo-prod-use1-ai-mcp-abcdefghij"
    error_message = "Both limits should apply to this gateway."
  }
}

run "logs_go_to_the_log_group_under_the_logs_key" {
  command = plan

  assert {
    condition = (
      aws_cloudwatch_log_group.gateway.retention_in_days == 90 &&
      aws_cloudwatch_log_group.gateway.kms_key_id == var.logs.logs_key_arn &&
      aws_cloudwatch_log_delivery_source.gateway.log_type == "APPLICATION_LOGS" &&
      aws_cloudwatch_log_delivery_source.gateway.resource_arn == "arn:aws:bedrock-agentcore:us-east-1:123456789012:gateway/ac-demo-prod-use1-ai-mcp-abcdefghij" &&
      aws_cloudwatch_log_delivery_destination.gateway.delivery_destination_configuration[0].destination_resource_arn == "arn:aws:logs:us-east-1:123456789012:log-group:/aws/vendedlogs/bedrock-agentcore/gateway/APPLICATION_LOGS/ac-demo-prod-use1-ai-mcp"
    )
    error_message = "The gateway's application logs should go to its log group, kept 90 days under the logs key."
  }

  assert {
    condition = (
      aws_cloudwatch_log_resource_policy.gateway.resource_arn == "arn:aws:logs:us-east-1:123456789012:log-group:/aws/vendedlogs/bedrock-agentcore/gateway/APPLICATION_LOGS/ac-demo-prod-use1-ai-mcp" &&
      jsondecode(aws_cloudwatch_log_resource_policy.gateway.policy_document).Statement[0].Principal.Service == "delivery.logs.amazonaws.com" &&
      jsondecode(aws_cloudwatch_log_resource_policy.gateway.policy_document).Statement[0].Condition.StringEquals["aws:SourceAccount"] == "123456789012"
    )
    error_message = "Only log delivery for this account should write to the log group."
  }
}

run "role_under_its_path_with_the_boundary" {
  command = plan

  variables {
    role_path                = "/ai/"
    permissions_boundary_arn = "arn:aws:iam::123456789012:policy/ai-boundary"
  }

  assert {
    condition     = aws_iam_role.service.path == "/ai/" && aws_iam_role.service.permissions_boundary == "arn:aws:iam::123456789012:policy/ai-boundary"
    error_message = "The service role should sit under role_path with the boundary."
  }
}
