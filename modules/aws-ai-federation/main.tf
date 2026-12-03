# Federation for an installation that runs outside AWS: one OIDC provider for its cluster, and
# two roles its workloads assume with their service account tokens. The gateway role invokes
# the account's application inference profiles; the search role calls AgentCore Web Search.
# Both are assumed and used only from the installation's egress addresses.
#
# Each role's permissions are one inline policy. Nothing here manages a role's attached
# policies exclusively, so a Deny attached by an AWS Budgets action (a hard spend limit)
# stays attached until the budget lifts it.

data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition

  # IAM keys the token's claims by the issuer without its scheme, trailing slash included.
  issuer = trimprefix(var.oidc_issuer_url, "https://")

  # The account field of the Web Search tool's ARN: AWS owns the tool, so AWS fixes this value.
  web_search_tool_owner = "aws"

  invoke_actions = [
    "bedrock:InvokeModel",
    "bedrock:InvokeModelWithResponseStream",
  ]

  application_inference_profiles = [
    for region in var.gateway.source_regions :
    "arn:${local.partition}:bedrock:${region}:${local.account_id}:application-inference-profile/*"
  ]

  # A use from outside the installation's addresses is denied, unless an AWS service makes the
  # call on the role's behalf, which carries the service's address.
  deny_outside_source_addresses = {
    Sid      = "DenyOutsideSourceAddresses"
    Effect   = "Deny"
    Action   = "*"
    Resource = "*"
    Condition = {
      NotIpAddress = { "aws:SourceIp" = var.source_ip_cidrs }
      Bool         = { "aws:ViaAWSService" = "false" }
    }
  }
}

resource "aws_iam_openid_connect_provider" "cluster" {
  # Exactly as the cluster reports it: STS matches it against the token's iss claim. IAM
  # fetches the thumbprint itself.
  url            = var.oidc_issuer_url
  client_id_list = ["sts.amazonaws.com"]
}

# Gateway role (model gateway → Amazon Bedrock Runtime)

resource "aws_iam_role" "gateway" {
  name                 = var.gateway.role_name
  description          = "Model gateway ${var.gateway.service_account}: invokes this account's application inference profiles"
  path                 = var.role_path
  max_session_duration = 3600
  permissions_boundary = var.permissions_boundary_arn

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "CallerServiceAccount"
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = aws_iam_openid_connect_provider.cluster.arn }
      Condition = {
        StringEquals = {
          "${local.issuer}:aud" = "sts.amazonaws.com"
          "${local.issuer}:sub" = "system:serviceaccount:${var.gateway.service_account}"
        }
        IpAddress = { "aws:SourceIp" = var.source_ip_cidrs }
      }
    }]
  })
}

resource "aws_iam_role_policy" "gateway" {
  name = "invoke-application-inference-profiles"
  role = aws_iam_role.gateway.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "InvokeApplicationInferenceProfiles"
        Effect   = "Allow"
        Action   = local.invoke_actions
        Resource = local.application_inference_profiles
      },
      {
        # The models behind a profile, in every Region it routes to, only through one of this
        # account's application inference profiles. A global profile is also authorised on the
        # model's Region-agnostic ARN.
        Sid    = "InvokeModelsThroughApplicationProfiles"
        Effect = "Allow"
        Action = local.invoke_actions
        Resource = [
          "arn:${local.partition}:bedrock:*::foundation-model/*",
          "arn:${local.partition}:bedrock:::foundation-model/*",
          "arn:${local.partition}:bedrock:*:${local.account_id}:inference-profile/*",
        ]
        Condition = {
          ArnLike = { "bedrock:InferenceProfileArn" = local.application_inference_profiles }
        }
      },
      local.deny_outside_source_addresses,
    ]
  })
}

# Search role (search proxy → AgentCore Web Search)

resource "aws_iam_role" "search" {
  name                 = var.search.role_name
  description          = "Search proxy ${var.search.service_account}: calls AgentCore Web Search"
  path                 = var.role_path
  max_session_duration = 3600
  permissions_boundary = var.permissions_boundary_arn

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "CallerServiceAccount"
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = aws_iam_openid_connect_provider.cluster.arn }
      Condition = {
        StringEquals = {
          "${local.issuer}:aud" = "sts.amazonaws.com"
          "${local.issuer}:sub" = "system:serviceaccount:${var.search.service_account}"
        }
        IpAddress = { "aws:SourceIp" = var.source_ip_cidrs }
      }
    }]
  })
}

resource "aws_iam_role_policy" "search" {
  name = "invoke-web-search"
  role = aws_iam_role.search.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "InvokeWebSearch"
        Effect = "Allow"
        Action = "bedrock-agentcore:InvokeWebSearch"
        Resource = [
          for region in var.search.regions :
          "arn:${local.partition}:bedrock-agentcore:${region}:${local.web_search_tool_owner}:tool/web-search.v1"
        ]
      },
      local.deny_outside_source_addresses,
    ]
  })
}
