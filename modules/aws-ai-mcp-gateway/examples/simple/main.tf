terraform {
  backend "local" {
    path = "terraform.tfstate"
  }
}

provider "aws" {
  region = "us-east-1"
}

provider "awscc" {
  region = "us-east-1"
}

# The keys come from the account's foundation layer in the gateway's Region.
module "mcp_gateway" {
  source = "../.."

  name         = "ac-demo-prod-use1-ai-mcp"
  data_key_arn = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"

  authorizer = {
    issuer_url      = "https://id.example.com"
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

output "gateway_url" {
  description = "For MCP Hub's server entry"
  value       = module.mcp_gateway.gateway_url
}
