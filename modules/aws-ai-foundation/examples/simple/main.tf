terraform {
  backend "local" {
    path = "terraform.tfstate"
  }
}

provider "aws" {
  region = "us-east-1"
}

# One call for each Region the account serves, named with the Region's short code.
module "foundation" {
  source   = "../.."
  for_each = { "us-east-1" = "use1", "us-west-2" = "usw2" }

  region = each.key

  names = {
    data_key_alias   = "kms-ac-demo-prod-${each.value}-ai-data"
    logs_key_alias   = "kms-ac-demo-prod-${each.value}-ai-logs"
    alerts_key_alias = "kms-ac-demo-prod-${each.value}-ai-alerts"
    alerts_topic     = "ac-demo-prod-${each.value}-ai-alerts"
  }

  alert_publishers = ["cloudwatch", "budgets"]
}

output "alerts_topic_arns" {
  description = "The account's alert topic in each Region"
  value       = { for region, foundation in module.foundation : region => foundation.alerts_topic_arn }
}
