terraform {
  backend "local" {
    path = "terraform.tfstate"
  }
}

provider "aws" {
  region = "us-east-1"
}

# The invocation log group and Bedrock's role come from the account's foundation layer.
module "inference" {
  source = "../.."

  regions = {
    "us-east-1" = {
      invocation_logging = {
        log_group_name = "/ac-demo-prod-use1/bedrock/model-invocations"
        role_arn       = "arn:aws:iam::123456789012:role/ai/iam-ac-demo-prod-use1-ai-invocation-logging"
      }
      profiles = {
        "ac-demo-prod-use1-nova-pro" = { system_profile_id = "us.amazon.nova-pro-v1:0" }
      }
      quota_requests = {
        nova-pro-tokens = { service_code = "bedrock", quota_code = "L-00000000", expected_peak = 400000 }
      }
    }
    "us-west-2" = {
      invocation_logging = {
        log_group_name = "/ac-demo-prod-usw2/bedrock/model-invocations"
        role_arn       = "arn:aws:iam::123456789012:role/ai/iam-ac-demo-prod-usw2-ai-invocation-logging"
      }
      profiles = {
        "ac-demo-prod-usw2-nova-pro" = { system_profile_id = "us.amazon.nova-pro-v1:0" }
      }
    }
  }
}

output "inference_profile_arns" {
  description = "The application inference profiles, for the model gateway's model list"
  value       = module.inference.inference_profile_arns
}
