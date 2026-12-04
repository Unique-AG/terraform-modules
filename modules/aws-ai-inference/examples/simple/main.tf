terraform {
  backend "local" {
    path = "terraform.tfstate"
  }
}

provider "aws" {
  region = "us-east-1"
}

# The keys and the alert topic come from the account's foundation layer.
module "inference" {
  source = "../.."

  regions = {
    "us-east-1" = {
      data_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"
      logs_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
      invocation_log_group_name  = "/ac-demo-prod-use1/bedrock/model-invocations"
      invocation_log_bucket_name = "s3-ac-demo-p-use1-invocations-123456789012"
      profiles = {
        "ac-demo-prod-use1-nova-pro" = { system_profile_id = "us.amazon.nova-pro-v1:0" }
      }
      quota_requests = {
        nova-pro-tokens = { service_code = "bedrock", quota_code = "L-00000000", expected_peak = 400000 }
      }
    }
    "us-west-2" = {
      data_key_arn               = "arn:aws:kms:us-west-2:123456789012:key/00000000-0000-0000-0000-000000000003"
      logs_key_arn               = "arn:aws:kms:us-west-2:123456789012:key/00000000-0000-0000-0000-000000000004"
      invocation_log_group_name  = "/ac-demo-prod-usw2/bedrock/model-invocations"
      invocation_log_bucket_name = "s3-ac-demo-p-usw2-invocations-123456789012"
      profiles = {
        "ac-demo-prod-usw2-nova-pro" = { system_profile_id = "us.amazon.nova-pro-v1:0" }
      }
    }
  }

  invocation_logging_role_name = "iam-ac-demo-prod-use1-ai-invocation-logging"
  permissions_boundary_arn     = null

  budget = {
    name            = "ac-demo-prod-ai-monthly"
    monthly_limit   = 10000
    spend_limit     = "hard"
    alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
    contacts        = ["owner@example.com"]
    stop_role_arns = [
      "arn:aws:iam::123456789012:role/iam-ac-demo-prod-use1-ai-gateway",
      "arn:aws:iam::123456789012:role/iam-ac-demo-prod-use1-ai-search",
    ]
    stop_role_name   = "iam-ac-demo-prod-use1-ai-budget-stop"
    stop_policy_name = "iam-ac-demo-prod-use1-ai-budget-stop-deny"
  }
}

output "inference_profile_arns" {
  description = "The application inference profiles, for the model gateway's model list"
  value       = module.inference.inference_profile_arns
}
