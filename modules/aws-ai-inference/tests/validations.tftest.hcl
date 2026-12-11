mock_provider "aws" {}

variables {
  regions = {
    "us-east-1" = {
      invocation_logging = {
        log_group_name = "/ac-demo-prod-use1/bedrock/model-invocations"
        role_arn       = "arn:aws:iam::123456789012:role/ai/iam-ac-demo-prod-use1-ai-invocation-logging"
      }
      profiles = {
        "ac-demo-prod-use1-nova-pro" = {
          system_profile_id = "us.amazon.nova-pro-v1:0"
        }
      }
      quota_requests = {}
    }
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
        invocation_logging = {
          log_group_name = "/ac-demo-prod-use1/bedrock/model-invocations"
          role_arn       = "arn:aws:iam::123456789012:role/ai/iam-ac-demo-prod-use1-ai-invocation-logging"
        }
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

run "invocation_logging_rejects_the_aws_prefix" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        invocation_logging = {
          log_group_name = "aws/bedrock"
          role_arn       = "arn:aws:iam::123456789012:role/ai/iam-ac-demo-prod-use1-ai-invocation-logging"
        }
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
        invocation_logging = {
          log_group_name = "/ac-demo-prod-use1/bedrock/model-invocations"
          role_arn       = "arn:aws:iam::123456789012:role/ai/iam-ac-demo-prod-use1-ai-invocation-logging"
        }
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
        invocation_logging = {
          log_group_name = "/ac-demo-prod-use1/bedrock/model-invocations"
          role_arn       = "arn:aws:iam::123456789012:role/ai/iam-ac-demo-prod-use1-ai-invocation-logging"
        }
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
        invocation_logging = {
          log_group_name = "/ac-demo-prod-use1/bedrock/model-invocations"
          role_arn       = "arn:aws:iam::123456789012:role/ai/iam-ac-demo-prod-use1-ai-invocation-logging"
        }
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
        invocation_logging = {
          log_group_name = "/ac-demo-prod-use1/bedrock/model-invocations"
          role_arn       = "arn:aws:iam::123456789012:role/ai/iam-ac-demo-prod-use1-ai-invocation-logging"
        }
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
        invocation_logging = {
          log_group_name = "/ac-demo-prod-use1/bedrock/model-invocations"
          role_arn       = "arn:aws:iam::123456789012:role/ai/iam-ac-demo-prod-use1-ai-invocation-logging"
        }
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

run "invocation_logging_rejects_a_policy_as_role" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        invocation_logging = {
          log_group_name = "/ac-demo-prod-use1/bedrock/model-invocations"
          role_arn       = "arn:aws:iam::123456789012:policy/ai/iam-ac-demo-prod-use1-ai-invocation-logging"
        }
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

run "quota_headroom_rejects_less_than_the_peak" {
  command = plan

  variables {
    quota_headroom = 0.9
  }

  expect_failures = [var.quota_headroom]
}
