mock_provider "aws" {}

variables {
  oidc_issuer_url = "https://eastus2.oic.prod-aks.azure.com/00000000-0000-0000-0000-000000000000/11111111-1111-1111-1111-111111111111/"
  source_ip_cidrs = ["203.0.113.10/32"]
  gateway = {
    role_name       = "iam-ac-demo-prod-euc2-ai-gateway"
    service_account = "system:litellm"
    source_regions  = ["us-east-1"]
  }
  search = {
    role_name       = "iam-ac-demo-prod-euc2-ai-search"
    service_account = "chat:search-proxy"
    regions         = ["us-east-1"]
  }
  permissions_boundary_arn = null
}

run "issuer_rejects_a_port" {
  command = plan

  variables {
    oidc_issuer_url = "https://issuer.example.com:8443/abc/"
  }

  expect_failures = [var.oidc_issuer_url]
}

run "source_addresses_reject_an_empty_list" {
  command = plan

  variables {
    source_ip_cidrs = []
  }

  expect_failures = [var.source_ip_cidrs]
}

run "source_addresses_reject_a_bare_address" {
  command = plan

  variables {
    source_ip_cidrs = ["203.0.113.10"]
  }

  expect_failures = [var.source_ip_cidrs]
}

run "source_addresses_reject_any_address" {
  command = plan

  variables {
    source_ip_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.source_ip_cidrs]
}

run "source_addresses_reject_a_repeat" {
  command = plan

  variables {
    source_ip_cidrs = ["203.0.113.10/32", "203.0.113.10/32"]
  }

  expect_failures = [var.source_ip_cidrs]
}

run "gateway_rejects_a_bad_role_name" {
  command = plan

  variables {
    gateway = {
      role_name       = "role with spaces"
      service_account = "system:litellm"
      source_regions  = ["us-east-1"]
    }
  }

  expect_failures = [var.gateway]
}

run "gateway_rejects_a_wildcard_service_account" {
  command = plan

  variables {
    gateway = {
      role_name       = "iam-ac-demo-prod-euc2-ai-gateway"
      service_account = "system:*"
      source_regions  = ["us-east-1"]
    }
  }

  expect_failures = [var.gateway]
}

run "gateway_rejects_no_source_region" {
  command = plan

  variables {
    gateway = {
      role_name       = "iam-ac-demo-prod-euc2-ai-gateway"
      service_account = "system:litellm"
      source_regions  = []
    }
  }

  expect_failures = [var.gateway]
}

run "gateway_rejects_a_bad_region" {
  command = plan

  variables {
    gateway = {
      role_name       = "iam-ac-demo-prod-euc2-ai-gateway"
      service_account = "system:litellm"
      source_regions  = ["US-EAST-1"]
    }
  }

  expect_failures = [var.gateway]
}

run "search_rejects_a_bad_role_name" {
  command = plan

  variables {
    search = {
      role_name       = "role/with/slashes"
      service_account = "chat:search-proxy"
      regions         = ["us-east-1"]
    }
  }

  expect_failures = [var.search]
}

run "search_rejects_a_service_account_without_namespace" {
  command = plan

  variables {
    search = {
      role_name       = "iam-ac-demo-prod-euc2-ai-search"
      service_account = "search-proxy"
      regions         = ["us-east-1"]
    }
  }

  expect_failures = [var.search]
}

run "search_rejects_no_region" {
  command = plan

  variables {
    search = {
      role_name       = "iam-ac-demo-prod-euc2-ai-search"
      service_account = "chat:search-proxy"
      regions         = []
    }
  }

  expect_failures = [var.search]
}

run "search_rejects_a_bad_region" {
  command = plan

  variables {
    search = {
      role_name       = "iam-ac-demo-prod-euc2-ai-search"
      service_account = "chat:search-proxy"
      regions         = ["eu_west_1"]
    }
  }

  expect_failures = [var.search]
}

run "search_rejects_the_gateway_role_name" {
  command = plan

  variables {
    search = {
      role_name       = "iam-ac-demo-prod-euc2-ai-gateway"
      service_account = "chat:search-proxy"
      regions         = ["us-east-1"]
    }
  }

  expect_failures = [var.search]
}

run "boundary_rejects_a_role_arn" {
  command = plan

  variables {
    permissions_boundary_arn = "arn:aws:iam::123456789012:role/boundary"
  }

  expect_failures = [var.permissions_boundary_arn]
}

run "role_path_rejects_a_missing_trailing_slash" {
  command = plan

  variables {
    role_path = "/ai"
  }

  expect_failures = [var.role_path]
}

run "role_path_rejects_a_space" {
  command = plan

  variables {
    role_path = "/a i/"
  }

  expect_failures = [var.role_path]
}

run "search_rejects_the_gateway_role_name_in_another_case" {
  command = plan

  variables {
    search = {
      role_name       = "IAM-AC-DEMO-PROD-EUC2-AI-GATEWAY"
      service_account = "chat:search-proxy"
      regions         = ["us-east-1"]
    }
  }

  expect_failures = [var.search]
}

run "search_rejects_the_gateway_service_account" {
  command = plan

  variables {
    search = {
      role_name       = "iam-ac-demo-prod-euc2-ai-search"
      service_account = "system:litellm"
      regions         = ["us-east-1"]
    }
  }

  expect_failures = [var.search]
}

run "boundary_accepts_an_aws_managed_policy" {
  command = plan

  variables {
    permissions_boundary_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
  }
}

run "role_path_accepts_printable_ascii" {
  command = plan

  variables {
    role_path = "/ai~team+ops/eu/"
  }
}

run "issuer_accepts_any_path_character" {
  command = plan

  variables {
    oidc_issuer_url = "https://ID.example.com/realms/team+ops:eu/a%20b/"
  }
}

run "issuer_rejects_more_than_255_characters" {
  command = plan

  variables {
    oidc_issuer_url = "https://id.example.com/${join("", [for index in range(233) : "a"])}"
  }

  expect_failures = [var.oidc_issuer_url]
}
