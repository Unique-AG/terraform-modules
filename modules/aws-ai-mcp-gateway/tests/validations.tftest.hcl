mock_provider "aws" {}

mock_provider "awscc" {}

variables {
  name         = "ac-demo-prod-use1-ai-mcp"
  data_key_arn = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"
  authorizer = {
    issuer_url      = "https://id.example.com/"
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

run "name_rejects_capitals" {
  command = plan

  variables {
    name = "AC-Demo-MCP"
  }

  expect_failures = [var.name]
}

run "name_rejects_a_double_hyphen" {
  command = plan

  variables {
    name = "ac--mcp"
  }

  expect_failures = [var.name]
}

run "data_key_rejects_an_alias" {
  command = plan

  variables {
    data_key_arn = "arn:aws:kms:us-east-1:123456789012:alias/ai-data"
  }

  expect_failures = [var.data_key_arn]
}

run "issuer_rejects_http" {
  command = plan

  variables {
    authorizer = {
      issuer_url      = "http://id.example.com"
      allowed_clients = ["000000000000000001"]
    }
  }

  expect_failures = [var.authorizer]
}

run "authorizer_needs_a_client" {
  command = plan

  variables {
    authorizer = {
      issuer_url      = "https://id.example.com"
      allowed_clients = []
    }
  }

  expect_failures = [var.authorizer]
}

run "authorizer_rejects_an_empty_audience" {
  command = plan

  variables {
    authorizer = {
      issuer_url        = "https://id.example.com"
      allowed_clients   = ["000000000000000001"]
      allowed_audiences = [""]
    }
  }

  expect_failures = [var.authorizer]
}

run "targets_reject_none" {
  command = plan

  variables {
    targets = {}
  }

  expect_failures = [var.targets]
}

run "targets_reject_a_trailing_hyphen" {
  command = plan

  variables {
    targets = { web-search- = { connector_id = "web-search", configuration_name = "WebSearch" } }
  }

  expect_failures = [var.targets]
}

run "targets_reject_an_unapproved_connector" {
  command = plan

  variables {
    targets = { web-search = { connector_id = "browser", configuration_name = "Browser" } }
  }

  expect_failures = [var.targets]
}

run "targets_reject_parameters_that_are_not_json" {
  command = plan

  variables {
    targets = { web-search = { connector_id = "web-search", configuration_name = "WebSearch", parameter_values = "domains=a" } }
  }

  expect_failures = [var.targets]
}

run "rate_limits_reject_zero" {
  command = plan

  variables {
    rate_limits = {
      per_target = { web-search = { requests_per_minute = 600, connections_per_second = 10 } }
      per_user   = { requests_per_minute = 0, connections_per_second = 2 }
    }
  }

  expect_failures = [var.rate_limits]
}

run "rate_limits_reject_a_fraction" {
  command = plan

  variables {
    rate_limits = {
      per_target = { web-search = { requests_per_minute = 600, connections_per_second = 1.5 } }
      per_user   = { requests_per_minute = 30, connections_per_second = 2 }
    }
  }

  expect_failures = [var.rate_limits]
}

run "rate_limits_must_list_every_target" {
  command = plan

  variables {
    rate_limits = {
      per_target = { other = { requests_per_minute = 600, connections_per_second = 10 } }
      per_user   = { requests_per_minute = 30, connections_per_second = 2 }
    }
  }

  expect_failures = [var.rate_limits]
}

run "service_role_rejects_a_slash" {
  command = plan

  variables {
    service_role_name = "ai/mcp-gateway"
  }

  expect_failures = [var.service_role_name]
}

run "role_path_rejects_a_missing_trailing_slash" {
  command = plan

  variables {
    role_path = "/ai"
  }

  expect_failures = [var.role_path]
}

run "boundary_rejects_a_role_arn" {
  command = plan

  variables {
    permissions_boundary_arn = "arn:aws:iam::123456789012:role/boundary"
  }

  expect_failures = [var.permissions_boundary_arn]
}

run "log_group_must_be_under_vendedlogs" {
  command = plan

  variables {
    logs = {
      log_group_name = "/ai/mcp-gateway"
      logs_key_arn   = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
      delivery_name  = "ac-demo-prod-use1-ai-mcp-logs"
    }
  }

  expect_failures = [var.logs]
}

run "logs_key_rejects_an_alias" {
  command = plan

  variables {
    logs = {
      log_group_name = "/aws/vendedlogs/bedrock-agentcore/gateway/APPLICATION_LOGS/ac-demo-prod-use1-ai-mcp"
      logs_key_arn   = "arn:aws:kms:us-east-1:123456789012:alias/ai-logs"
      delivery_name  = "ac-demo-prod-use1-ai-mcp-logs"
    }
  }

  expect_failures = [var.logs]
}

run "delivery_name_rejects_a_slash" {
  command = plan

  variables {
    logs = {
      log_group_name = "/aws/vendedlogs/bedrock-agentcore/gateway/APPLICATION_LOGS/ac-demo-prod-use1-ai-mcp"
      logs_key_arn   = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
      delivery_name  = "ai/mcp"
    }
  }

  expect_failures = [var.logs]
}

run "retention_rejects_a_period_cloudwatch_lacks" {
  command = plan

  variables {
    logs = {
      log_group_name    = "/aws/vendedlogs/bedrock-agentcore/gateway/APPLICATION_LOGS/ac-demo-prod-use1-ai-mcp"
      logs_key_arn      = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
      delivery_name     = "ac-demo-prod-use1-ai-mcp-logs"
      retention_in_days = 100
    }
  }

  expect_failures = [var.logs]
}

run "name_rejects_more_than_48_letters_or_digits" {
  command = plan

  variables {
    name = "abcdefghij-abcdefghij-abcdefghij-abcdefghij-abcdefghi"
  }

  expect_failures = [var.name]
}

run "name_accepts_48_letters_or_digits_with_hyphens" {
  command = plan

  variables {
    name = "abcdefghij-abcdefghij-abcdefghij-abcdefghij-abcdefgh"
  }
}
