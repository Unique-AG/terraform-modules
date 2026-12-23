mock_provider "aws" {
  override_during = plan

  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }

  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }

  mock_resource "aws_iam_openid_connect_provider" {
    defaults = { arn = "arn:aws:iam::123456789012:oidc-provider/eastus2.oic.prod-aks.azure.com/00000000-0000-0000-0000-000000000000/11111111-1111-1111-1111-111111111111/" }
  }
}

variables {
  oidc_issuer_url = "https://eastus2.oic.prod-aks.azure.com/00000000-0000-0000-0000-000000000000/11111111-1111-1111-1111-111111111111/"
  source_ip_cidrs = ["203.0.113.10/32", "198.51.100.0/30"]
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

run "provider_takes_the_issuer_as_the_cluster_reports_it" {
  command = plan

  assert {
    condition     = aws_iam_openid_connect_provider.cluster.url == var.oidc_issuer_url && aws_iam_openid_connect_provider.cluster.client_id_list == toset(["sts.amazonaws.com"])
    error_message = "The OIDC provider should use the issuer URL unchanged and the STS audience."
  }

  assert {
    condition     = output.oidc_issuer == "eastus2.oic.prod-aks.azure.com/00000000-0000-0000-0000-000000000000/11111111-1111-1111-1111-111111111111/"
    error_message = "oidc_issuer should drop the scheme and keep the trailing slash."
  }
}

run "gateway_trust_binds_issuer_service_account_and_addresses" {
  command = plan

  assert {
    condition = jsondecode(aws_iam_role.gateway.assume_role_policy).Statement[0].Condition.StringEquals == {
      "eastus2.oic.prod-aks.azure.com/00000000-0000-0000-0000-000000000000/11111111-1111-1111-1111-111111111111/:aud" = "sts.amazonaws.com"
      "eastus2.oic.prod-aks.azure.com/00000000-0000-0000-0000-000000000000/11111111-1111-1111-1111-111111111111/:sub" = "system:serviceaccount:system:litellm"
    }
    error_message = "The gateway role's trust should require the STS audience and the model gateway's service account."
  }

  assert {
    condition     = jsondecode(aws_iam_role.gateway.assume_role_policy).Statement[0].Condition.IpAddress["aws:SourceIp"] == ["203.0.113.10/32", "198.51.100.0/30"]
    error_message = "The gateway role should be assumed only from the source addresses."
  }

  assert {
    condition     = jsondecode(aws_iam_role.gateway.assume_role_policy).Statement[0].Principal.Federated == aws_iam_openid_connect_provider.cluster.arn
    error_message = "The gateway role should trust only the cluster's OIDC provider."
  }
}

run "gateway_invokes_only_application_inference_profiles" {
  command = plan

  assert {
    condition = jsondecode(aws_iam_role_policy.gateway.policy).Statement[0].Resource == [
      "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/*",
      "arn:aws:bedrock:eu-west-1:123456789012:application-inference-profile/*",
    ]
    error_message = "The gateway role should invoke this account's application inference profiles in each source Region."
  }

  assert {
    condition = jsondecode(aws_iam_role_policy.gateway.policy).Statement[1].Condition.ArnLike["bedrock:InferenceProfileArn"] == [
      "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/*",
      "arn:aws:bedrock:eu-west-1:123456789012:application-inference-profile/*",
    ]
    error_message = "Models and system profiles should be reachable only through this account's application inference profiles."
  }

  assert {
    condition = jsondecode(aws_iam_role_policy.gateway.policy).Statement[2].Resource == [
      "arn:aws:bedrock:us-east-1:123456789012:project/default",
      "arn:aws:bedrock:eu-west-1:123456789012:project/default",
    ]
    error_message = "The gateway role should run calls in this account's default project in each source Region, and no other project."
  }

  assert {
    condition = jsondecode(aws_iam_role_policy.gateway.policy).Statement[3] == {
      Sid      = "DenyOutsideSourceAddresses"
      Effect   = "Deny"
      Action   = "*"
      Resource = "*"
      Condition = {
        NotIpAddress = { "aws:SourceIp" = ["203.0.113.10/32", "198.51.100.0/30"] }
        Bool         = { "aws:ViaAWSService" = "false" }
      }
    }
    error_message = "The gateway role should be denied everything from outside the source addresses."
  }
}

run "search_role_calls_only_web_search_in_its_regions" {
  command = plan

  variables {
    search = {
      role_name       = "iam-ac-demo-prod-euc2-ai-search"
      service_account = "search:search-proxy"
      regions         = ["us-east-1", "us-west-2"]
    }
  }

  assert {
    condition     = jsondecode(aws_iam_role.search.assume_role_policy).Statement[0].Condition.StringEquals["eastus2.oic.prod-aks.azure.com/00000000-0000-0000-0000-000000000000/11111111-1111-1111-1111-111111111111/:sub"] == "system:serviceaccount:search:search-proxy"
    error_message = "The search role's trust should name the search proxy's service account."
  }

  assert {
    condition = jsondecode(aws_iam_role_policy.search.policy).Statement[0] == {
      Sid    = "InvokeWebSearch"
      Effect = "Allow"
      Action = "bedrock-agentcore:InvokeWebSearch"
      Resource = [
        "arn:aws:bedrock-agentcore:us-east-1:aws:tool/web-search.v1",
        "arn:aws:bedrock-agentcore:us-west-2:aws:tool/web-search.v1",
      ]
    }
    error_message = "The search role should call only the Web Search tool, in each of its Regions."
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.search.policy).Statement[1].Effect == "Deny" && jsondecode(aws_iam_role_policy.search.policy).Statement[1].Condition.NotIpAddress["aws:SourceIp"] == ["203.0.113.10/32", "198.51.100.0/30"]
    error_message = "The search role should be denied everything from outside the source addresses."
  }
}

run "no_permissions_boundary_when_null" {
  command = plan

  assert {
    condition     = aws_iam_role.gateway.permissions_boundary == null && aws_iam_role.search.permissions_boundary == null
    error_message = "Neither role should carry a boundary when permissions_boundary_arn is null."
  }
}

run "permissions_boundary_on_both_roles" {
  command = plan

  variables {
    permissions_boundary_arn = "arn:aws:iam::123456789012:policy/boundary"
  }

  assert {
    condition     = aws_iam_role.gateway.permissions_boundary == "arn:aws:iam::123456789012:policy/boundary" && aws_iam_role.search.permissions_boundary == "arn:aws:iam::123456789012:policy/boundary"
    error_message = "Both roles should carry the permissions boundary."
  }
}

run "roles_at_the_root_path_by_default" {
  command = plan

  assert {
    condition     = aws_iam_role.gateway.path == "/" && aws_iam_role.search.path == "/"
    error_message = "Both roles should sit at the root path unless role_path is set."
  }
}

run "roles_under_their_own_path" {
  command = plan

  variables {
    role_path = "/ai/"
  }

  assert {
    condition     = aws_iam_role.gateway.path == "/ai/" && aws_iam_role.search.path == "/ai/"
    error_message = "Both roles should sit under role_path."
  }
}
