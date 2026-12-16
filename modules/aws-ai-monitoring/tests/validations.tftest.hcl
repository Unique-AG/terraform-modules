mock_provider "aws" {}

mock_provider "archive" {}

variables {
  regions = {
    "us-east-1" = {
      name_prefix     = "ac-demo-prod-use1-ai"
      alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
      logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
      profiles = {
        nova-pro = {
          arn               = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh"
          metric_model_id   = "abcd1234efgh"
          latency_target_ms = 5000
        }
      }
    }
  }
  canary = {
    role_name = "iam-ac-demo-prod-use1-ai-canary"
  }
  permissions_boundary_arn = null
  dashboard_name           = "ac-demo-prod-ai"
}

run "regions_reject_none" {
  command = plan

  variables {
    regions = {}
  }

  expect_failures = [var.regions]
}

run "profiles_reject_an_empty_metric_model_id" {
  command = plan

  variables {
    regions = {
      us-east-1 = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "", latency_target_ms = 5000 } }
      }
    }
  }

  expect_failures = [var.regions]
}

run "regions_reject_a_name" {
  command = plan

  variables {
    regions = {
      "virginia" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000 } }
      }
    }
  }

  expect_failures = [var.regions]
}

run "name_prefix_rejects_uppercase" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "AC-demo"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000 } }
      }
    }
  }

  expect_failures = [var.regions]
}

run "topic_rejects_another_region" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-west-2:123456789012:ac-demo-prod-usw2-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000 } }
      }
    }
  }

  expect_failures = [var.regions]
}

run "logs_key_rejects_an_alias" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:alias/ai-logs"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000 } }
      }
    }
  }

  expect_failures = [var.regions]
}

run "profile_rejects_a_system_profile" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:inference-profile/us.amazon.nova-pro-v1:0", metric_model_id = "us.amazon.nova-pro-v1:0", latency_target_ms = 5000 } }
      }
    }
  }

  expect_failures = [var.regions]
}

run "profile_rejects_a_name_too_long_for_its_schedule" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000 } }
      }
    }
  }

  expect_failures = [var.regions]
}

run "request_body_rejects_text" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { titan = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", request_body = "ok", latency_target_ms = 2000 } }
      }
    }
  }

  expect_failures = [var.regions]
}

run "latency_rejects_a_fraction" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 0.5 } }
      }
    }
  }

  expect_failures = [var.regions]
}

run "bedrock_latency_rejects_zero" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000, bedrock_latency_target_ms = 0 } }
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
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000 } }
        quotas          = { q = { service_code = "bedrock", quota_code = "L_1234ABCD", usage = [{ namespace = "AWS/Bedrock", metric_name = "EstimatedTPMQuotaUsage", dimensions = { ModelId = "m" } }] } }
      }
    }
  }

  expect_failures = [var.regions]
}

run "quota_rejects_per_hour" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000 } }
        quotas          = { q = { service_code = "bedrock", quota_code = "L-0000000A", usage = [{ namespace = "AWS/Bedrock", metric_name = "EstimatedTPMQuotaUsage", dimensions = { ModelId = "m" } }], per = "hour" } }
      }
    }
  }

  expect_failures = [var.regions]
}

run "quota_rejects_no_usage" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000 } }
        quotas          = { q = { service_code = "bedrock", quota_code = "L-0000000A", usage = [] } }
      }
    }
  }

  expect_failures = [var.regions]
}

run "quota_rejects_more_than_ten_usage_metrics" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000 } }
        quotas = { q = { service_code = "bedrock", quota_code = "L-0000000A", usage = [
          for index in range(11) : { namespace = "AWS/Bedrock", metric_name = "Invocations", dimensions = { ModelId = "model-${index}" } }
        ] } }
      }
    }
  }

  expect_failures = [var.regions]
}

run "gateway_rejects_another_region" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000 } }
        gateways        = { mcp = "arn:aws:bedrock-agentcore:us-west-2:123456789012:gateway/ac-demo-mcp-abcdefghij" }
      }
    }
  }

  expect_failures = [var.regions]
}

run "web_search_rejects_zero" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000 } }
        web_search      = { latency_target_ms = 0 }
      }
    }
  }

  expect_failures = [var.regions]
}

run "canary_rejects_an_aws_namespace" {
  command = plan

  variables {
    canary = { role_name = "iam-ac-demo-prod-use1-ai-canary", metric_namespace = "AWS/Canary" }
  }

  expect_failures = [var.canary]
}

run "canary_rejects_an_unoffered_retention" {
  command = plan

  variables {
    canary = { role_name = "iam-ac-demo-prod-use1-ai-canary", retention_in_days = 100 }
  }

  expect_failures = [var.canary]
}

run "thresholds_reject_a_percent_over_100" {
  command = plan

  variables {
    thresholds = { bedrock_server_error_percent = 101 }
  }

  expect_failures = [var.thresholds]
}

run "thresholds_reject_a_fraction_of_a_period" {
  command = plan

  variables {
    thresholds = { sustained_periods = 1.5 }
  }

  expect_failures = [var.thresholds]
}

run "thresholds_reject_more_quota_datapoints_than_periods" {
  command = plan

  variables {
    thresholds = { quota_periods = 3, quota_datapoints_to_alarm = 4 }
  }

  expect_failures = [var.thresholds]
}

run "thresholds_reject_no_canary_periods" {
  command = plan

  variables {
    thresholds = { canary_periods = 0 }
  }

  expect_failures = [var.thresholds]
}

run "role_path_rejects_no_trailing_slash" {
  command = plan

  variables {
    role_path = "/ai"
  }

  expect_failures = [var.role_path]
}

run "boundary_rejects_a_role" {
  command = plan

  variables {
    permissions_boundary_arn = "arn:aws:iam::123456789012:role/ai/boundary"
  }

  expect_failures = [var.permissions_boundary_arn]
}

run "dashboard_rejects_spaces" {
  command = plan

  variables {
    dashboard_name = "ac demo"
  }

  expect_failures = [var.dashboard_name]
}

run "logs_key_accepts_a_multi_region_key" {
  command = plan

  variables {
    regions = {
      us-east-1 = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/mrk-0123456789abcdef0123456789abcdef"
        profiles = {
          nova-pro = {
            arn               = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcdef123456"
            metric_model_id   = "abcdef123456"
            latency_target_ms = 5000
          }
        }
      }
    }
  }
}

run "role_path_accepts_printable_ascii" {
  command = plan

  variables {
    role_path = "/ai~team+ops/eu/"
  }
}

run "role_path_rejects_a_space" {
  command = plan

  variables {
    role_path = "/ai team/"
  }

  expect_failures = [var.role_path]
}

run "boundary_accepts_an_aws_managed_policy" {
  command = plan

  variables {
    permissions_boundary_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
  }
}

run "canary_accepts_a_namespace_with_a_space" {
  command = plan

  variables {
    canary = { role_name = "iam-ac-demo-prod-use1-ai-canary", metric_namespace = "AI Services/Canary" }
  }
}

run "canary_rejects_a_namespace_of_spaces" {
  command = plan

  variables {
    canary = { role_name = "iam-ac-demo-prod-use1-ai-canary", metric_namespace = "   " }
  }

  expect_failures = [var.canary]
}

run "canary_rejects_a_namespace_starting_with_a_colon" {
  command = plan

  variables {
    canary = { role_name = "iam-ac-demo-prod-use1-ai-canary", metric_namespace = ":Canary" }
  }

  expect_failures = [var.canary]
}

run "regions_accept_the_european_sovereign_cloud" {
  command = plan

  variables {
    regions = {
      eusc-de-east-1 = {
        name_prefix     = "ac-demo-prod-dee1-ai"
        alert_topic_arn = "arn:aws-eusc:sns:eusc-de-east-1:123456789012:ac-demo-prod-dee1-ai-alerts"
        logs_key_arn    = "arn:aws-eusc:kms:eusc-de-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles = {
          nova-pro = {
            arn               = "arn:aws-eusc:bedrock:eusc-de-east-1:123456789012:application-inference-profile/abcd1234efgh"
            metric_model_id   = "abcd1234efgh"
            latency_target_ms = 5000
          }
        }
      }
    }
  }
}

run "quota_accepts_a_service_code_with_capitals" {
  command = plan

  variables {
    regions = {
      us-east-1 = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        quotas = {
          services = {
            service_code = "AWSCloudMap"
            quota_code   = "L-0000000A"
            usage        = [{ namespace = "AWS/Usage", metric_name = "ResourceCount", dimensions = { Service = "CloudMap" } }]
          }
        }
      }
    }
  }
}

run "data_events_reject_a_bucket_arn" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000 } }
        data_events     = { trail_name = "ac-demo-data-events", bucket_name = "arn:aws:s3:::store", kms_key_arn = "arn:aws:kms:us-east-1:210987654321:key/00000000-0000-0000-0000-000000000009" }
      }
    }
  }

  expect_failures = [var.regions]
}

run "data_events_reject_a_key_in_another_region" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000 } }
        data_events     = { trail_name = "ac-demo-data-events", bucket_name = "s3-org-log-archive-data-events-210987654321", kms_key_arn = "arn:aws:kms:eu-west-1:210987654321:key/00000000-0000-0000-0000-000000000009" }
      }
    }
  }

  expect_failures = [var.regions]
}

run "slack_rejects_a_bad_channel" {
  command = plan

  variables {
    slack = { configuration_name = "ac-demo-prod-ai-alerts", team_id = "T0123ABCDE", channel_id = "#alerts", role_name = "iam-ac-demo-prod-use1-ai-chatbot", policy_name = "iam-ac-demo-prod-use1-ai-chatbot-notifications" }
  }

  expect_failures = [var.slack]
}

run "slack_rejects_a_region_without_its_control_plane" {
  command = plan

  variables {
    slack = { configuration_name = "ac-demo-prod-ai-alerts", team_id = "T0123ABCDE", channel_id = "C0123ABCDE", role_name = "iam-ac-demo-prod-use1-ai-chatbot", policy_name = "iam-ac-demo-prod-use1-ai-chatbot-notifications", region = "us-east-1" }
  }

  expect_failures = [var.slack]
}

run "data_events_accept_a_multi_region_key" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000 } }
        data_events     = { trail_name = "ac-demo-data-events", bucket_name = "s3-org-log-archive-data-events-210987654321", kms_key_arn = "arn:aws:kms:us-east-1:210987654321:key/mrk-0123456789abcdef0123456789abcdef" }
      }
    }
  }
}

run "data_events_reject_a_key_alias" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        profiles        = { nova-pro = { arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh", metric_model_id = "abcd1234efgh", latency_target_ms = 5000 } }
        data_events     = { trail_name = "ac-demo-data-events", bucket_name = "s3-org-log-archive-data-events-210987654321", kms_key_arn = "arn:aws:kms:us-east-1:210987654321:alias/org-log-archive" }
      }
    }
  }

  expect_failures = [var.regions]
}

run "slack_accepts_every_id_aws_accepts" {
  command = plan

  variables {
    slack = { configuration_name = "ac-demo-prod-ai-alerts", team_id = "E0123ABCDE", channel_id = "D0123abcde", role_name = "iam-ac-demo-prod-use1-ai-chatbot", policy_name = "iam-ac-demo-prod-use1-ai-chatbot-notifications" }
  }
}

run "data_events_reject_a_trail_name_with_adjacent_hyphens" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        data_events     = { trail_name = "ac-demo--data-events", bucket_name = "s3-org-log-archive-data-events-210987654321", kms_key_arn = "arn:aws:kms:us-east-1:210987654321:key/mrk-0123456789abcdef0123456789abcdef" }
      }
    }
  }

  expect_failures = [var.regions]
}

run "data_events_accept_names_with_periods" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        data_events     = { trail_name = "ac.demo.data-events", bucket_name = "org.log-archive.data-events", kms_key_arn = "arn:aws:kms:us-east-1:210987654321:key/mrk-0123456789abcdef0123456789abcdef" }
      }
    }
  }
}

run "data_events_reject_a_trail_named_like_an_ip_address" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        data_events     = { trail_name = "192.168.5.4", bucket_name = "s3-org-log-archive-data-events-210987654321", kms_key_arn = "arn:aws:kms:us-east-1:210987654321:key/mrk-0123456789abcdef0123456789abcdef" }
      }
    }
  }

  expect_failures = [var.regions]
}

run "data_events_reject_a_bucket_with_adjacent_periods" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        data_events     = { trail_name = "ac-demo-data-events", bucket_name = "org..data-events", kms_key_arn = "arn:aws:kms:us-east-1:210987654321:key/mrk-0123456789abcdef0123456789abcdef" }
      }
    }
  }

  expect_failures = [var.regions]
}

run "data_events_reject_a_bucket_named_like_an_ip_address" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        data_events     = { trail_name = "ac-demo-data-events", bucket_name = "192.168.5.4", kms_key_arn = "arn:aws:kms:us-east-1:210987654321:key/mrk-0123456789abcdef0123456789abcdef" }
      }
    }
  }

  expect_failures = [var.regions]
}

run "slack_rejects_the_canary_role_name_in_another_case" {
  command = plan

  variables {
    slack = { configuration_name = "ac-demo-prod-ai-alerts", team_id = "T0123ABCDE", channel_id = "C0123ABCDE", role_name = upper(var.canary.role_name), policy_name = "iam-ac-demo-prod-use1-ai-chatbot-notifications" }
  }

  expect_failures = [var.slack]
}
