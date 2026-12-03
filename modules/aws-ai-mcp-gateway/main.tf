# The MCP gateway of an AI services account: MCP Hub calls it with a user's
# token from the installation's Zitadel, which the gateway's JWT authorizer checks. The
# installation holds no AWS credential for it. The gateway offers only the approved tools,
# limits each tool and each user, and logs to the account under its keys.
#
# The gateway sits in the provider's Region, which must offer every target, such as Web
# Search. The awscc provider must be configured for the same Region.

data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

data "aws_region" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
  region     = data.aws_region.current.region

  # A gateway's ID is its name, a hyphen and ten characters, so this matches only this
  # gateway, before it exists.
  gateway_arn_pattern = "arn:${local.partition}:bedrock-agentcore:${local.region}:${local.account_id}:gateway/${var.name}-*"

  # AWS fixes the ARN of the Web Search tool, owned by the account "aws".
  web_search_tool_arn = "arn:${local.partition}:bedrock-agentcore:${local.region}:aws:tool/web-search.v1"

  connector_actions = {
    web-search = { action = "bedrock-agentcore:InvokeWebSearch", resource = local.web_search_tool_arn }
  }
  connectors = distinct([for target in values(var.targets) : target.connector_id])

  discovery_url = "${trimsuffix(var.authorizer.issuer_url, "/")}/.well-known/openid-configuration"

  agentcore_endpoint = "bedrock-agentcore.${local.region}.amazonaws.com"
}

resource "aws_iam_role" "service" {
  name                 = var.service_role_name
  description          = "AgentCore MCP gateway ${var.name}: calls its approved tools"
  path                 = var.role_path
  permissions_boundary = var.permissions_boundary_arn

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "ThisGateway"
      Effect    = "Allow"
      Principal = { Service = "bedrock-agentcore.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account_id }
        ArnLike      = { "aws:SourceArn" = local.gateway_arn_pattern }
      }
    }]
  })
}

# Inline, so a Budgets action's Deny attached to this role stays until the budget lifts it.
resource "aws_iam_role_policy" "service" {
  name = "call-approved-tools"
  role = aws_iam_role.service.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [{
        Sid      = "InvokeThisGateway"
        Effect   = "Allow"
        Action   = "bedrock-agentcore:InvokeGateway"
        Resource = local.gateway_arn_pattern
      }],
      [for connector in local.connectors : {
        Sid      = "Call${replace(title(replace(connector, "-", " ")), " ", "")}"
        Effect   = "Allow"
        Action   = local.connector_actions[connector].action
        Resource = local.connector_actions[connector].resource
      }],
      [
        {
          Sid      = "DescribeTheDataKey"
          Effect   = "Allow"
          Action   = "kms:DescribeKey"
          Resource = var.data_key_arn
          Condition = {
            StringEquals = { "kms:ViaService" = local.agentcore_endpoint }
          }
        },
        {
          Sid      = "UseTheDataKeyForThisGateway"
          Effect   = "Allow"
          Action   = ["kms:Decrypt", "kms:GenerateDataKey"]
          Resource = var.data_key_arn
          Condition = {
            StringEquals = { "kms:ViaService" = local.agentcore_endpoint }
            StringLike   = { "kms:EncryptionContext:aws:bedrock-agentcore-gateway:arn" = local.gateway_arn_pattern }
          }
        },
        {
          Sid      = "GrantTheDataKeyForThisGateway"
          Effect   = "Allow"
          Action   = "kms:CreateGrant"
          Resource = var.data_key_arn
          Condition = {
            StringEquals = {
              "kms:ViaService"          = local.agentcore_endpoint
              "kms:GrantConstraintType" = "EncryptionContextSubset"
            }
            "ForAllValues:StringEquals" = { "kms:GrantOperations" = ["Decrypt", "GenerateDataKey"] }
            StringLike                  = { "kms:EncryptionContext:aws:bedrock-agentcore-gateway:arn" = local.gateway_arn_pattern }
          }
        },
      ],
    )
  })
}

resource "aws_bedrockagentcore_gateway" "this" {
  name            = var.name
  description     = "MCP gateway: approved tools for the installation's users, through MCP Hub"
  protocol_type   = "MCP"
  role_arn        = aws_iam_role.service.arn
  kms_key_arn     = var.data_key_arn
  authorizer_type = "CUSTOM_JWT"

  authorizer_configuration {
    custom_jwt_authorizer {
      discovery_url    = local.discovery_url
      allowed_clients  = var.authorizer.allowed_clients
      allowed_audience = length(var.authorizer.allowed_audiences) > 0 ? var.authorizer.allowed_audiences : null
    }
  }

  depends_on = [aws_iam_role_policy.service]
}

resource "aws_bedrockagentcore_gateway_target" "this" {
  for_each = var.targets

  gateway_identifier = aws_bedrockagentcore_gateway.this.gateway_id
  name               = each.key
  description        = "Approved tool: the ${each.value.connector_id} connector"

  credential_provider_configuration {
    gateway_iam_role {}
  }

  target_configuration {
    mcp {
      connector {
        source {
          connector_id = each.value.connector_id
          version      = each.value.version
        }

        configuration {
          name             = each.value.configuration_name
          parameter_values = each.value.parameter_values
        }
      }
    }
  }
}

resource "awscc_bedrockagentcore_gateway_rate_limit" "per_target" {
  gateway_identifier = aws_bedrockagentcore_gateway.this.gateway_id
  description        = "Requests and connections for each approved tool"
  dimension_keys     = ["targetName"]

  entries = [for target, limit in var.rate_limits.per_target : {
    dimensions  = { targetName = target }
    requests    = [{ period = "minute", rate = limit.requests_per_minute }]
    connections = [{ period = "second", rate = limit.connections_per_second }]
  }]

  depends_on = [aws_bedrockagentcore_gateway_target.this]
}

# The wildcard entry is the bucket for every value of the claim, so each user gets the rate.
resource "awscc_bedrockagentcore_gateway_rate_limit" "per_user" {
  gateway_identifier = aws_bedrockagentcore_gateway.this.gateway_id
  description        = "Requests and connections for each user"
  dimension_keys     = ["$.context.jwt.sub"]

  entries = [{
    dimensions  = { "$.context.jwt.sub" = "*" }
    requests    = [{ period = "minute", rate = var.rate_limits.per_user.requests_per_minute }]
    connections = [{ period = "second", rate = var.rate_limits.per_user.connections_per_second }]
  }]
}
