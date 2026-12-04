mock_provider "aws" {}

variables {
  regions = {
    "us-east-1" = {
      data_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"
      logs_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
      invocation_log_group_name  = "/ac-demo-prod-use1/bedrock/model-invocations"
      invocation_log_bucket_name = "s3-ac-demo-p-use1-invocations-123456789012"
      profiles = {
        "ac-demo-prod-use1-nova-pro" = {
          system_profile_id = "us.amazon.nova-pro-v1:0"
        }
      }
      quota_requests = {}
    }
  }
  invocation_logging_role_name = "iam-ac-demo-prod-use1-ai-invocation-logging"
  permissions_boundary_arn     = null
  budget = {
    name            = "ac-demo-prod-ai-monthly"
    monthly_limit   = 10000
    spend_limit     = "soft"
    alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
    contacts        = ["owner@example.com"]
  }
}

run "regions_reject_none" {
  command = plan

  variables {
    regions = {}
  }

  expect_failures = [var.regions]
}

run "regions_reject_a_name" {
  command = plan

  variables {
    regions = {
      virginia = {
        data_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"
        logs_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        invocation_log_group_name  = "/ac-demo-prod-use1/bedrock/model-invocations"
        invocation_log_bucket_name = "s3-ac-demo-p-use1-invocations-123456789012"
        profiles = {
          "ac-demo-prod-use1-nova-pro" = {
            system_profile_id = "us.amazon.nova-pro-v1:0"
          }
        }
        quota_requests = {}
      }
    }
  }

  expect_failures = [var.regions]
}

run "key_rejects_an_alias" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        data_key_arn               = "arn:aws:kms:us-east-1:123456789012:alias/ai-data"
        logs_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        invocation_log_group_name  = "/ac-demo-prod-use1/bedrock/model-invocations"
        invocation_log_bucket_name = "s3-ac-demo-p-use1-invocations-123456789012"
        profiles = {
          "ac-demo-prod-use1-nova-pro" = {
            system_profile_id = "us.amazon.nova-pro-v1:0"
          }
        }
        quota_requests = {}
      }
    }
  }

  expect_failures = [var.regions]
}

run "key_rejects_another_region" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        data_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"
        logs_key_arn               = "arn:aws:kms:us-west-2:123456789012:key/00000000-0000-0000-0000-000000000002"
        invocation_log_group_name  = "/ac-demo-prod-use1/bedrock/model-invocations"
        invocation_log_bucket_name = "s3-ac-demo-p-use1-invocations-123456789012"
        profiles = {
          "ac-demo-prod-use1-nova-pro" = {
            system_profile_id = "us.amazon.nova-pro-v1:0"
          }
        }
        quota_requests = {}
      }
    }
  }

  expect_failures = [var.regions]
}

run "log_group_rejects_the_aws_prefix" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        data_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"
        logs_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        invocation_log_group_name  = "aws/bedrock"
        invocation_log_bucket_name = "s3-ac-demo-p-use1-invocations-123456789012"
        profiles = {
          "ac-demo-prod-use1-nova-pro" = {
            system_profile_id = "us.amazon.nova-pro-v1:0"
          }
        }
        quota_requests = {}
      }
    }
  }

  expect_failures = [var.regions]
}

run "bucket_rejects_capitals" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        data_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"
        logs_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        invocation_log_group_name  = "/ac-demo-prod-use1/bedrock/model-invocations"
        invocation_log_bucket_name = "S3-Invocations"
        profiles = {
          "ac-demo-prod-use1-nova-pro" = {
            system_profile_id = "us.amazon.nova-pro-v1:0"
          }
        }
        quota_requests = {}
      }
    }
  }

  expect_failures = [var.regions]
}

run "profile_rejects_both_sources" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        data_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"
        logs_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        invocation_log_group_name  = "/ac-demo-prod-use1/bedrock/model-invocations"
        invocation_log_bucket_name = "s3-ac-demo-p-use1-invocations-123456789012"
        profiles = {
          "ac-demo-prod-use1-nova-pro" = {
            system_profile_id = "us.amazon.nova-pro-v1:0"
            model_id          = "amazon.nova-pro-v1:0"
          }
        }
        quota_requests = {}
      }
    }
  }

  expect_failures = [var.regions]
}

run "profile_rejects_no_source" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        data_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"
        logs_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        invocation_log_group_name  = "/ac-demo-prod-use1/bedrock/model-invocations"
        invocation_log_bucket_name = "s3-ac-demo-p-use1-invocations-123456789012"
        profiles = {
          "ac-demo-prod-use1-nova-pro" = {}
        }
        quota_requests = {}
      }
    }
  }

  expect_failures = [var.regions]
}

run "profile_rejects_a_dot_in_its_name" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        data_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"
        logs_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        invocation_log_group_name  = "/ac-demo-prod-use1/bedrock/model-invocations"
        invocation_log_bucket_name = "s3-ac-demo-p-use1-invocations-123456789012"
        profiles = {
          "ac.demo" = {
            model_id = "amazon.nova-pro-v1:0"
          }
        }
        quota_requests = {}
      }
    }
  }

  expect_failures = [var.regions]
}

run "quota_rejects_a_bad_code" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        data_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"
        logs_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        invocation_log_group_name  = "/ac-demo-prod-use1/bedrock/model-invocations"
        invocation_log_bucket_name = "s3-ac-demo-p-use1-invocations-123456789012"
        profiles = {
          "ac-demo-prod-use1-nova-pro" = {
            system_profile_id = "us.amazon.nova-pro-v1:0"
          }
        }
        quota_requests = {
          tokens = {
            service_code  = "bedrock"
            quota_code    = "Q-1"
            expected_peak = 100
          }
        }
      }
    }
  }

  expect_failures = [var.regions]
}

run "quota_rejects_a_zero_peak" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        data_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"
        logs_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        invocation_log_group_name  = "/ac-demo-prod-use1/bedrock/model-invocations"
        invocation_log_bucket_name = "s3-ac-demo-p-use1-invocations-123456789012"
        profiles = {
          "ac-demo-prod-use1-nova-pro" = {
            system_profile_id = "us.amazon.nova-pro-v1:0"
          }
        }
        quota_requests = {
          tokens = {
            service_code  = "bedrock"
            quota_code    = "L-0000000A"
            expected_peak = 0
          }
        }
      }
    }
  }

  expect_failures = [var.regions]
}

run "retention_rejects_a_period_cloudwatch_lacks" {
  command = plan

  variables {
    invocation_log_retention_in_days = 100
  }

  expect_failures = [var.invocation_log_retention_in_days]
}

run "logging_role_rejects_a_slash" {
  command = plan

  variables {
    invocation_logging_role_name = "ai/logging"
  }

  expect_failures = [var.invocation_logging_role_name]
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

run "budget_rejects_a_colon_in_its_name" {
  command = plan

  variables {
    budget = {
      name            = "ai:monthly"
      monthly_limit   = 10000
      spend_limit     = "soft"
      alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
      contacts        = ["owner@example.com"]
    }
  }

  expect_failures = [var.budget]
}

run "budget_rejects_a_zero_limit" {
  command = plan

  variables {
    budget = {
      name            = "ac-demo-prod-ai-monthly"
      monthly_limit   = 0
      spend_limit     = "soft"
      alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
      contacts        = ["owner@example.com"]
    }
  }

  expect_failures = [var.budget]
}

run "budget_rejects_an_unknown_spend_limit" {
  command = plan

  variables {
    budget = {
      name            = "ac-demo-prod-ai-monthly"
      monthly_limit   = 10000
      spend_limit     = "strict"
      alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
      contacts        = ["owner@example.com"]
    }
  }

  expect_failures = [var.budget]
}

run "budget_rejects_a_queue_as_topic" {
  command = plan

  variables {
    budget = {
      name            = "ac-demo-prod-ai-monthly"
      monthly_limit   = 10000
      spend_limit     = "soft"
      alert_topic_arn = "arn:aws:sqs:us-east-1:123456789012:alerts"
      contacts        = ["owner@example.com"]
    }
  }

  expect_failures = [var.budget]
}

run "budget_rejects_a_contact_without_a_domain" {
  command = plan

  variables {
    budget = {
      name            = "ac-demo-prod-ai-monthly"
      monthly_limit   = 10000
      spend_limit     = "soft"
      alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
      contacts        = ["owner"]
    }
  }

  expect_failures = [var.budget]
}

run "budget_rejects_eleven_contacts" {
  command = plan

  variables {
    budget = {
      name            = "ac-demo-prod-ai-monthly"
      monthly_limit   = 10000
      spend_limit     = "soft"
      alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
      contacts        = ["owner0@example.com", "owner1@example.com", "owner2@example.com", "owner3@example.com", "owner4@example.com", "owner5@example.com", "owner6@example.com", "owner7@example.com", "owner8@example.com", "owner9@example.com", "owner10@example.com"]
    }
  }

  expect_failures = [var.budget]
}

run "soft_limit_rejects_stop_roles" {
  command = plan

  variables {
    budget = {
      name            = "ac-demo-prod-ai-monthly"
      monthly_limit   = 10000
      spend_limit     = "soft"
      alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
      contacts        = ["owner@example.com"]
      stop_role_arns  = ["arn:aws:iam::123456789012:role/iam-ac-demo-prod-use1-ai-gateway"]
    }
  }

  expect_failures = [var.budget]
}

run "hard_limit_needs_stop_roles" {
  command = plan

  variables {
    budget = {
      name             = "ac-demo-prod-ai-monthly"
      monthly_limit    = 10000
      spend_limit      = "hard"
      alert_topic_arn  = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
      contacts         = ["owner@example.com"]
      stop_role_arns   = []
      stop_role_name   = "iam-ac-demo-prod-use1-ai-budget-stop"
      stop_policy_name = "iam-ac-demo-prod-use1-ai-budget-stop-deny"
    }
  }

  expect_failures = [var.budget]
}

run "hard_limit_rejects_a_policy_arn_as_role" {
  command = plan

  variables {
    budget = {
      name             = "ac-demo-prod-ai-monthly"
      monthly_limit    = 10000
      spend_limit      = "hard"
      alert_topic_arn  = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
      contacts         = ["owner@example.com"]
      stop_role_arns   = ["arn:aws:iam::123456789012:policy/gateway"]
      stop_role_name   = "iam-ac-demo-prod-use1-ai-budget-stop"
      stop_policy_name = "iam-ac-demo-prod-use1-ai-budget-stop-deny"
    }
  }

  expect_failures = [var.budget]
}

run "hard_limit_rejects_a_slash_in_the_stop_role_name" {
  command = plan

  variables {
    budget = {
      name             = "ac-demo-prod-ai-monthly"
      monthly_limit    = 10000
      spend_limit      = "hard"
      alert_topic_arn  = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
      contacts         = ["owner@example.com"]
      stop_role_arns   = ["arn:aws:iam::123456789012:role/iam-ac-demo-prod-use1-ai-gateway"]
      stop_role_name   = "ai/stop"
      stop_policy_name = "iam-ac-demo-prod-use1-ai-budget-stop-deny"
    }
  }

  expect_failures = [var.budget]
}

run "hard_limit_rejects_a_slash_in_the_stop_policy_name" {
  command = plan

  variables {
    budget = {
      name             = "ac-demo-prod-ai-monthly"
      monthly_limit    = 10000
      spend_limit      = "hard"
      alert_topic_arn  = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
      contacts         = ["owner@example.com"]
      stop_role_arns   = ["arn:aws:iam::123456789012:role/iam-ac-demo-prod-use1-ai-gateway"]
      stop_role_name   = "iam-ac-demo-prod-use1-ai-budget-stop"
      stop_policy_name = "ai/deny"
    }
  }

  expect_failures = [var.budget]
}
