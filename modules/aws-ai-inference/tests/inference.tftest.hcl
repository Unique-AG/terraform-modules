mock_provider "aws" {
  override_during = plan

  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }

  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }

  mock_resource "aws_s3_bucket" {
    defaults = { arn = "arn:aws:s3:::s3-ac-demo-p-use1-invocations-123456789012" }
  }

  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/iam-ac-demo-prod-use1-ai-role" }
  }

  mock_resource "aws_iam_policy" {
    defaults = { arn = "arn:aws:iam::123456789012:policy/ai/iam-ac-demo-prod-use1-ai-budget-stop-deny" }
  }
}

variables {
  regions = {
    "us-east-1" = {
      data_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"
      logs_key_arn               = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
      invocation_log_group_name  = "/ac-demo-prod-use1/bedrock/model-invocations"
      invocation_log_bucket_name = "s3-ac-demo-p-use1-invocations-123456789012"
      profiles = {
        "ac-demo-prod-use1-nova-pro" = { system_profile_id = "us.amazon.nova-pro-v1:0" }
        "ac-demo-prod-use1-titan"    = { model_id = "amazon.titan-embed-text-v2:0" }
      }
      quota_requests = {
        nova-pro-tokens = { service_code = "bedrock", quota_code = "L-0000000A", expected_peak = 333 }
      }
    }
    "us-west-2" = {
      data_key_arn               = "arn:aws:kms:us-west-2:123456789012:key/00000000-0000-0000-0000-000000000003"
      logs_key_arn               = "arn:aws:kms:us-west-2:123456789012:key/00000000-0000-0000-0000-000000000004"
      invocation_log_group_name  = "/ac-demo-prod-usw2/bedrock/model-invocations"
      invocation_log_bucket_name = "s3-ac-demo-p-usw2-invocations-123456789012"
      profiles = {
        "ac-demo-prod-usw2-nova-pro" = { system_profile_id = "us.amazon.nova-pro-v1:0" }
      }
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

run "invocation_logs_go_to_the_log_group_and_large_bodies_to_the_bucket" {
  command = plan

  assert {
    condition = alltrue([
      for region, config in aws_bedrock_model_invocation_logging_configuration.this :
      config.region == region &&
      config.logging_config[0].text_data_delivery_enabled &&
      config.logging_config[0].image_data_delivery_enabled &&
      config.logging_config[0].video_data_delivery_enabled &&
      config.logging_config[0].embedding_data_delivery_enabled &&
      config.logging_config[0].cloudwatch_config[0].log_group_name == var.regions[region].invocation_log_group_name &&
      config.logging_config[0].cloudwatch_config[0].large_data_delivery_s3_config[0].key_prefix == "invocation-bodies" &&
      length(config.logging_config[0].s3_config) == 0
    ])
    error_message = "Each Region should log text, image, embedding and video to its log group, large bodies to its bucket, and nothing straight to S3."
  }
}

run "log_group_keeps_90_days_under_the_logs_key" {
  command = plan

  assert {
    condition = (
      aws_cloudwatch_log_group.invocations["us-east-1"].retention_in_days == 90 &&
      aws_cloudwatch_log_group.invocations["us-east-1"].kms_key_id == "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002" &&
      aws_cloudwatch_log_group.invocations["us-west-2"].region == "us-west-2"
    )
    error_message = "The invocation log group should keep 90 days under the Region's logs key."
  }
}

run "bucket_is_private_encrypted_versioned_and_expires" {
  command = plan

  assert {
    condition = one([
      for rule in aws_s3_bucket_server_side_encryption_configuration.invocation_bodies["us-east-1"].rule :
      one(rule.apply_server_side_encryption_by_default).kms_master_key_id
    ]) == "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000001"
    error_message = "The bucket should be encrypted under the Region's data key."
  }

  assert {
    condition = (
      aws_s3_bucket_public_access_block.invocation_bodies["us-east-1"].block_public_policy &&
      aws_s3_bucket_ownership_controls.invocation_bodies["us-east-1"].rule[0].object_ownership == "BucketOwnerEnforced" &&
      aws_s3_bucket_versioning.invocation_bodies["us-east-1"].versioning_configuration[0].status == "Enabled"
    )
    error_message = "The bucket should block public access, disable ACLs and keep versions."
  }

  assert {
    condition = one([
      for rule in aws_s3_bucket_lifecycle_configuration.invocation_bodies["us-east-1"].rule :
      rule.expiration[0].days == 90 && rule.noncurrent_version_expiration[0].noncurrent_days == 1
      if rule.id == "expire-invocation-bodies"
    ]) == true
    error_message = "Invocation bodies should expire after 90 days, and their expired versions a day later."
  }
}

run "only_bedrock_in_this_account_and_region_writes_to_the_bucket" {
  command = plan

  assert {
    condition     = [for s in jsondecode(aws_s3_bucket_policy.invocation_bodies["us-east-1"].policy).Statement : s.Sid] == ["AmazonBedrockLogsWrite", "DenyInsecureTransport"]
    error_message = "The bucket policy should allow Bedrock's delivery and deny requests without TLS."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_s3_bucket_policy.invocation_bodies["us-east-1"].policy).Statement : s
      if s.Sid == "AmazonBedrockLogsWrite"
      && s.Action == "s3:PutObject"
      && s.Resource == "arn:aws:s3:::s3-ac-demo-p-use1-invocations-123456789012/invocation-bodies/AWSLogs/123456789012/BedrockModelInvocationLogs/*"
      && s.Condition.ArnLike["aws:SourceArn"] == "arn:aws:bedrock:us-east-1:123456789012:*"
    ]) != null
    error_message = "Bedrock should write only under the invocation prefix, for this account's Bedrock in this Region."
  }
}

run "logging_role_trusts_bedrock_in_this_account_and_writes_only_the_invocation_streams" {
  command = plan

  assert {
    condition = (
      jsondecode(aws_iam_role.invocation_logging.assume_role_policy).Statement[0].Principal.Service == "bedrock.amazonaws.com" &&
      jsondecode(aws_iam_role.invocation_logging.assume_role_policy).Statement[0].Condition.StringEquals["aws:SourceAccount"] == "123456789012" &&
      jsondecode(aws_iam_role.invocation_logging.assume_role_policy).Statement[0].Condition.ArnLike["aws:SourceArn"] == ["arn:aws:bedrock:us-east-1:123456789012:*", "arn:aws:bedrock:us-west-2:123456789012:*"]
    )
    error_message = "The logging role should trust only Bedrock in this account and its source Regions."
  }

  assert {
    condition = jsondecode(aws_iam_role_policy.invocation_logging.policy).Statement[0].Resource == [
      "arn:aws:logs:us-east-1:123456789012:log-group:/ac-demo-prod-use1/bedrock/model-invocations:log-stream:aws/bedrock/modelinvocations",
      "arn:aws:logs:us-west-2:123456789012:log-group:/ac-demo-prod-usw2/bedrock/model-invocations:log-stream:aws/bedrock/modelinvocations",
    ]
    error_message = "The logging role should write only Bedrock's stream in each invocation log group."
  }

  assert {
    condition     = aws_iam_role.invocation_logging.path == "/" && aws_iam_role.invocation_logging.permissions_boundary == null
    error_message = "The logging role should sit at the root path without a boundary by default."
  }
}

run "soft_limit_notifies_and_stops_nothing" {
  command = plan

  assert {
    condition = (
      aws_budgets_budget.account.limit_amount == "10000" &&
      aws_budgets_budget.account.time_unit == "MONTHLY" &&
      length(aws_budgets_budget.account.notification) == 4 &&
      alltrue([
        for n in aws_budgets_budget.account.notification :
        n.subscriber_sns_topic_arns == toset(["arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"]) && n.subscriber_email_addresses == toset(["owner@example.com"])
      ])
    )
    error_message = "The budget should notify the alert topic and the contacts at four points."
  }

  assert {
    condition     = toset([for n in aws_budgets_budget.account.notification : "${n.notification_type}-${n.threshold}"]) == toset(["ACTUAL-80", "ACTUAL-100", "FORECASTED-80", "FORECASTED-100"])
    error_message = "The budget should notify at 80% and 100% of actual and forecast spend."
  }

  assert {
    condition     = length(aws_budgets_budget_action.stop) == 0 && length(aws_iam_policy.budget_stop) == 0 && length(aws_iam_role.budget_stop) == 0
    error_message = "A soft limit should create no action, Deny policy or role."
  }
}

run "hard_limit_attaches_the_deny_to_the_named_roles_at_100_percent" {
  command = plan

  variables {
    role_path                = "/ai/"
    permissions_boundary_arn = "arn:aws:iam::123456789012:policy/ai-boundary"
    budget = {
      name            = "ac-demo-prod-ai-monthly"
      monthly_limit   = 10000
      spend_limit     = "hard"
      alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
      contacts        = ["owner@example.com"]
      stop_role_arns = [
        "arn:aws:iam::123456789012:role/ai/iam-ac-demo-prod-use1-ai-gateway",
        "arn:aws:iam::123456789012:role/ai/iam-ac-demo-prod-use1-ai-search",
      ]
      stop_role_name   = "iam-ac-demo-prod-use1-ai-budget-stop"
      stop_policy_name = "iam-ac-demo-prod-use1-ai-budget-stop-deny"
    }
  }

  assert {
    condition = (
      aws_budgets_budget_action.stop[0].action_type == "APPLY_IAM_POLICY" &&
      aws_budgets_budget_action.stop[0].approval_model == "AUTOMATIC" &&
      aws_budgets_budget_action.stop[0].notification_type == "ACTUAL" &&
      aws_budgets_budget_action.stop[0].action_threshold[0].action_threshold_value == 100 &&
      aws_budgets_budget_action.stop[0].definition[0].iam_action_definition[0].roles == toset(["iam-ac-demo-prod-use1-ai-gateway", "iam-ac-demo-prod-use1-ai-search"])
    )
    error_message = "The action should attach the policy automatically at 100% of actual spend to the named roles."
  }

  assert {
    condition = (
      jsondecode(aws_iam_policy.budget_stop[0].policy).Statement[0].Effect == "Deny" &&
      jsondecode(aws_iam_policy.budget_stop[0].policy).Statement[0].Action == ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream", "bedrock-agentcore:InvokeWebSearch"]
    )
    error_message = "The policy should deny model and search calls."
  }

  assert {
    condition = (
      jsondecode(aws_iam_role_policy.budget_stop[0].policy).Statement[0].Action == ["iam:AttachRolePolicy", "iam:DetachRolePolicy"] &&
      tolist(jsondecode(aws_iam_role_policy.budget_stop[0].policy).Statement[0].Resource) == var.budget.stop_role_arns &&
      jsondecode(aws_iam_role_policy.budget_stop[0].policy).Statement[0].Condition.ArnEquals["iam:PolicyARN"] == "arn:aws:iam::123456789012:policy/ai/iam-ac-demo-prod-use1-ai-budget-stop-deny"
    )
    error_message = "The Budgets role should attach and detach only the Deny, only on the named roles."
  }

  assert {
    condition     = jsondecode(aws_iam_role.budget_stop[0].assume_role_policy).Statement[0].Principal.Service == "budgets.amazonaws.com" && jsondecode(aws_iam_role.budget_stop[0].assume_role_policy).Statement[0].Condition.StringEquals["aws:SourceAccount"] == "123456789012"
    error_message = "The Budgets role should trust only Budgets in this account."
  }

  assert {
    condition = (
      aws_iam_role.budget_stop[0].path == "/ai/" && aws_iam_role.invocation_logging.path == "/ai/" &&
      aws_iam_policy.budget_stop[0].path == "/ai/" &&
      aws_iam_role.budget_stop[0].permissions_boundary == "arn:aws:iam::123456789012:policy/ai-boundary" &&
      aws_iam_role.invocation_logging.permissions_boundary == "arn:aws:iam::123456789012:policy/ai-boundary"
    )
    error_message = "Both roles should sit under role_path with the boundary, and the Deny under role_path."
  }

  assert {
    condition     = toset([for s in aws_budgets_budget_action.stop[0].subscriber : "${s.subscription_type}:${s.address}"]) == toset(["SNS:arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts", "EMAIL:owner@example.com"])
    error_message = "The stop should alert the topic and the contacts."
  }
}

run "hard_limit_rejects_a_role_in_another_account" {
  command = plan

  variables {
    budget = {
      name             = "ac-demo-prod-ai-monthly"
      monthly_limit    = 10000
      spend_limit      = "hard"
      alert_topic_arn  = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
      contacts         = []
      stop_role_arns   = ["arn:aws:iam::210987654321:role/iam-ac-demo-prod-use1-ai-gateway"]
      stop_role_name   = "iam-ac-demo-prod-use1-ai-budget-stop"
      stop_policy_name = "iam-ac-demo-prod-use1-ai-budget-stop-deny"
    }
  }

  expect_failures = [aws_budgets_budget_action.stop]
}
