mock_provider "aws" {
  override_during = plan

  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }

  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
}

variables {
  regions = {
    "us-east-1" = {
      invocation_logging = {
        log_group_name = "/ac-demo-prod-use1/bedrock/model-invocations"
        role_arn       = "arn:aws:iam::123456789012:role/ai/iam-ac-demo-prod-use1-ai-invocation-logging"
      }
      profiles = {
        "ac-demo-prod-use1-nova-pro" = { system_profile_id = "us.amazon.nova-pro-v1:0" }
        "ac-demo-prod-use1-titan"    = { model_id = "amazon.titan-embed-text-v2:0" }
      }
      quota_requests = {
        nova-pro-tokens = { service_code = "bedrock", quota_code = "L-0000000A", expected_peak = 333 }
      }
    }
    "us-west-2" = {
      invocation_logging = null
      profiles = {
        "ac-demo-prod-usw2-nova-pro" = { system_profile_id = "us.amazon.nova-pro-v1:0" }
      }
    }
  }
}

run "profiles_copy_a_system_profile_or_a_model_in_their_region" {
  command = plan

  assert {
    condition = (
      aws_bedrock_inference_profile.this["us-east-1/ac-demo-prod-use1-nova-pro"].model_source[0].copy_from == "arn:aws:bedrock:us-east-1:123456789012:inference-profile/us.amazon.nova-pro-v1:0" &&
      aws_bedrock_inference_profile.this["us-east-1/ac-demo-prod-use1-titan"].model_source[0].copy_from == "arn:aws:bedrock:us-east-1::foundation-model/amazon.titan-embed-text-v2:0" &&
      aws_bedrock_inference_profile.this["us-west-2/ac-demo-prod-usw2-nova-pro"].model_source[0].copy_from == "arn:aws:bedrock:us-west-2:123456789012:inference-profile/us.amazon.nova-pro-v1:0"
    )
    error_message = "A system profile should be copied by its ARN in this account and Region, a model by its foundation-model ARN."
  }

  assert {
    condition     = aws_bedrock_inference_profile.this["us-west-2/ac-demo-prod-usw2-nova-pro"].region == "us-west-2" && aws_bedrock_inference_profile.this["us-west-2/ac-demo-prod-usw2-nova-pro"].name == "ac-demo-prod-usw2-nova-pro"
    error_message = "Each profile should carry its name and sit in its Region."
  }

  assert {
    condition     = can(regex("^([0-9a-zA-Z:.][ _-]?)+$", aws_bedrock_inference_profile.this["us-east-1/ac-demo-prod-use1-nova-pro"].description))
    error_message = "The description should fit the pattern Bedrock accepts."
  }
}

run "profile_ids_and_arns_by_region_and_name" {
  command = plan

  override_resource {
    target          = aws_bedrock_inference_profile.this["us-east-1/ac-demo-prod-use1-nova-pro"]
    override_during = plan
    values = {
      id  = "aaaa1111bbbb"
      arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/aaaa1111bbbb"
    }
  }

  override_resource {
    target          = aws_bedrock_inference_profile.this["us-east-1/ac-demo-prod-use1-titan"]
    override_during = plan
    values = {
      id  = "cccc2222dddd"
      arn = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/cccc2222dddd"
    }
  }

  override_resource {
    target          = aws_bedrock_inference_profile.this["us-west-2/ac-demo-prod-usw2-nova-pro"]
    override_during = plan
    values = {
      id  = "eeee3333ffff"
      arn = "arn:aws:bedrock:us-west-2:123456789012:application-inference-profile/eeee3333ffff"
    }
  }

  assert {
    condition = jsonencode(output.inference_profile_ids) == jsonencode({
      "us-east-1" = {
        "ac-demo-prod-use1-nova-pro" = "aaaa1111bbbb"
        "ac-demo-prod-use1-titan"    = "cccc2222dddd"
      }
      "us-west-2" = {
        "ac-demo-prod-usw2-nova-pro" = "eeee3333ffff"
      }
    })
    error_message = "Each profile's ID should be under its Region and name."
  }

  assert {
    condition = jsonencode(output.inference_profile_arns) == jsonencode({
      "us-east-1" = {
        "ac-demo-prod-use1-nova-pro" = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/aaaa1111bbbb"
        "ac-demo-prod-use1-titan"    = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/cccc2222dddd"
      }
      "us-west-2" = {
        "ac-demo-prod-usw2-nova-pro" = "arn:aws:bedrock:us-west-2:123456789012:application-inference-profile/eeee3333ffff"
      }
    })
    error_message = "Each profile's ARN should be under its Region and name."
  }
}

run "quota_requested_at_one_and_a_half_times_the_peak" {
  command = plan

  assert {
    condition     = aws_servicequotas_service_quota.this["us-east-1/nova-pro-tokens"].value == 500 && aws_servicequotas_service_quota.this["us-east-1/nova-pro-tokens"].region == "us-east-1"
    error_message = "The quota should be requested at 1.5 times the peak, rounded up, in its Region."
  }

  assert {
    condition     = length(aws_servicequotas_service_quota.this) == 1
    error_message = "Only the listed quota requests should be made."
  }
}

run "quota_already_higher_keeps_its_value" {
  command = plan

  override_data {
    target = data.aws_servicequotas_service_quota.current["us-east-1/nova-pro-tokens"]
    values = { value = 800 }
  }

  assert {
    condition     = aws_servicequotas_service_quota.this["us-east-1/nova-pro-tokens"].value == 800
    error_message = "A quota already above the request should keep its value, since the provider can't ask for less."
  }

  assert {
    condition     = output.quota_values["us-east-1/nova-pro-tokens"] == 500
    error_message = "The output should report the value requested, not the quota's current value."
  }
}

run "quota_follows_the_headroom" {
  command = plan

  variables {
    quota_headroom = 2
  }

  assert {
    condition     = aws_servicequotas_service_quota.this["us-east-1/nova-pro-tokens"].value == 666 && output.quota_values["us-east-1/nova-pro-tokens"] == 666
    error_message = "The quota should be requested at quota_headroom times the peak."
  }
}

run "quota_at_1_2_times_100_requests_120" {
  command = plan

  variables {
    quota_headroom = 1.2
    regions = {
      "us-east-1" = {
        invocation_logging = null
        profiles = {
          "ac-demo-prod-use1-nova-pro" = { system_profile_id = "us.amazon.nova-pro-v1:0" }
        }
        quota_requests = {
          nova-pro-tokens = { service_code = "bedrock", quota_code = "L-0000000A", expected_peak = 100 }
        }
      }
    }
  }

  assert {
    condition     = aws_servicequotas_service_quota.this["us-east-1/nova-pro-tokens"].value == 120
    error_message = "100 at a headroom of 1.2 should request 120, not 121."
  }
}

run "invocation_logs_hold_metadata_only" {
  command = plan

  assert {
    condition = (
      aws_bedrock_model_invocation_logging_configuration.this["us-east-1"].region == "us-east-1" &&
      !aws_bedrock_model_invocation_logging_configuration.this["us-east-1"].logging_config[0].text_data_delivery_enabled &&
      !aws_bedrock_model_invocation_logging_configuration.this["us-east-1"].logging_config[0].image_data_delivery_enabled &&
      !aws_bedrock_model_invocation_logging_configuration.this["us-east-1"].logging_config[0].video_data_delivery_enabled &&
      !aws_bedrock_model_invocation_logging_configuration.this["us-east-1"].logging_config[0].embedding_data_delivery_enabled &&
      length(aws_bedrock_model_invocation_logging_configuration.this["us-east-1"].logging_config[0].s3_config) == 0 &&
      length(aws_bedrock_model_invocation_logging_configuration.this["us-east-1"].logging_config[0].cloudwatch_config[0].large_data_delivery_s3_config) == 0
    )
    error_message = "The Region should log metadata only: no text, image, embedding or video data, and nothing to S3."
  }

  assert {
    condition = (
      aws_bedrock_model_invocation_logging_configuration.this["us-east-1"].logging_config[0].cloudwatch_config[0].log_group_name == "/ac-demo-prod-use1/bedrock/model-invocations" &&
      aws_bedrock_model_invocation_logging_configuration.this["us-east-1"].logging_config[0].cloudwatch_config[0].role_arn == "arn:aws:iam::123456789012:role/ai/iam-ac-demo-prod-use1-ai-invocation-logging"
    )
    error_message = "The Region should log to the log group and with the role it is given."
  }
}

run "region_without_invocation_logging_keeps_its_setting" {
  command = plan

  assert {
    condition     = keys(aws_bedrock_model_invocation_logging_configuration.this) == ["us-east-1"]
    error_message = "A Region whose invocation_logging is null should get no logging configuration."
  }
}
