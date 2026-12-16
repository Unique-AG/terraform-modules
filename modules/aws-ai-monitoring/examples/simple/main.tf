terraform {
  backend "local" {
    path = "terraform.tfstate"
  }
}

provider "aws" {
  region = "us-east-1"
}

# The topics and keys come from the account's foundation layer, the profiles from its ai
# layer, the gateway from its gateways layer, and the store from the organisation's Log Archive.
module "monitoring" {
  source = "../.."

  regions = {
    "us-east-1" = {
      name_prefix     = "ac-demo-prod-use1-ai"
      alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
      logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
      profiles = {
        nova-pro = {
          arn                       = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh"
          metric_model_id           = "abcd1234efgh"
          latency_target_ms         = 5000
          bedrock_latency_target_ms = 30000
        }
        titan-embed = {
          arn               = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/ijkl5678mnop"
          metric_model_id   = "ijkl5678mnop"
          request_body      = jsonencode({ inputText = "ok" })
          latency_target_ms = 2000
        }
      }
      quotas = {
        nova-pro-tokens = {
          service_code = "bedrock"
          quota_code   = "L-00000000"
          usage = [{
            namespace   = "AWS/Bedrock"
            metric_name = "EstimatedTPMQuotaUsage"
            dimensions  = { ModelId = "abcd1234efgh" }
          }]
        }
      }
      gateways = {
        mcp = "arn:aws:bedrock-agentcore:us-east-1:123456789012:gateway/ac-demo-prod-use1-mcp-abcdefghij"
      }
      web_search = { latency_target_ms = 3000 }
      data_events = {
        trail_name  = "ac-demo-prod-use1-ai-data-events"
        bucket_name = "s3-org-log-archive-data-events-210987654321"
        kms_key_arn = "arn:aws:kms:us-east-1:210987654321:key/00000000-0000-0000-0000-000000000009"
      }
    }
  }

  canary = {
    role_name = "iam-ac-demo-prod-use1-ai-canary"
  }

  role_path                = "/ai/"
  permissions_boundary_arn = "arn:aws:iam::123456789012:policy/ai/iam-ac-demo-prod-use1-ai-permissions-boundary"
  dashboard_name           = "ac-demo-prod-ai"

  slack = {
    configuration_name = "ac-demo-prod-ai-alerts"
    team_id            = "T0123ABCDE"
    channel_id         = "C0123ABCDE"
    role_name          = "iam-ac-demo-prod-use1-ai-chatbot"
    policy_name        = "iam-ac-demo-prod-use1-ai-chatbot-notifications"
  }
}

output "canary_role_arn" {
  description = "The canary's role"
  value       = module.monitoring.canary_role_arn
}
