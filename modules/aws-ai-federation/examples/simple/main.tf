terraform {
  backend "local" {
    path = "terraform.tfstate"
  }
}

provider "aws" {
  region = "us-east-1"
}

module "federation" {
  source = "../.."

  oidc_issuer_url = "https://eastus2.oic.prod-aks.azure.com/00000000-0000-0000-0000-000000000000/11111111-1111-1111-1111-111111111111/"
  source_ip_cidrs = ["203.0.113.10/32"]

  gateway = {
    role_name       = "iam-ac-demo-prod-euc2-ai-gateway"
    service_account = "system:litellm"
    source_regions  = ["us-east-1", "eu-west-1"]
  }

  search = {
    role_name       = "iam-ac-demo-prod-euc2-ai-search"
    service_account = "chat:search-proxy"
    regions         = ["us-east-1"]
  }

  permissions_boundary_arn = null
}

output "gateway_role_arn" {
  description = "Set as the model gateway's AWS_ROLE_ARN"
  value       = module.federation.gateway_role_arn
}

output "search_role_arn" {
  description = "Set as the search proxy's AWS_ROLE_ARN"
  value       = module.federation.search_role_arn
}
