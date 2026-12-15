mock_provider "aws" {
  override_during = plan

  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }

  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }

  mock_data "aws_region" {
    defaults = { region = "us-east-1" }
  }

  mock_resource "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000000" }
  }

  mock_resource "aws_sns_topic" {
    defaults = { arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts" }
  }

  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/iam-ac-demo-prod-use1-ai-invocation-logging" }
  }
}

variables {
  names = {
    data_key_alias          = "kms-ac-demo-prod-use1-ai-data"
    logs_key_alias          = "kms-ac-demo-prod-use1-ai-logs"
    alerts_key_alias        = "kms-ac-demo-prod-use1-ai-alerts"
    alerts_topic            = "ac-demo-prod-use1-ai-alerts"
    invocation_log_group    = "/ac-demo-prod-use1/bedrock/model-invocations"
    invocation_logging_role = "iam-ac-demo-prod-use1-ai-invocation-logging"
  }
  permissions_boundary_arn = null
}

run "keys_rotate_and_carry_their_aliases" {
  command = plan

  assert {
    condition = alltrue([
      aws_kms_key.data.enable_key_rotation,
      aws_kms_key.logs.enable_key_rotation,
      aws_kms_key.alerts.enable_key_rotation,
      aws_kms_key.data.deletion_window_in_days == 30,
    ])
    error_message = "Every key should rotate and wait 30 days before deletion by default."
  }

  assert {
    condition = (
      aws_kms_alias.data.name == "alias/kms-ac-demo-prod-use1-ai-data" &&
      aws_kms_alias.logs.name == "alias/kms-ac-demo-prod-use1-ai-logs" &&
      aws_kms_alias.alerts.name == "alias/kms-ac-demo-prod-use1-ai-alerts"
    )
    error_message = "Each alias should be the given name under alias/."
  }
}

run "data_key_allows_only_iam_policies" {
  command = plan

  assert {
    condition     = [for s in jsondecode(aws_kms_key.data.policy).Statement : s.Sid] == ["EnableIAMPolicies"]
    error_message = "The data key should only let IAM policies in the account grant its use, and name no AWS service."
  }
}

run "logs_key_serves_only_log_groups" {
  command = plan

  assert {
    condition     = [for s in jsondecode(aws_kms_key.logs.policy).Statement : s.Sid] == ["EnableIAMPolicies", "CloudWatchLogsEncryptsLogGroups"]
    error_message = "The logs key should allow IAM policies and CloudWatch Logs, and nothing else."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_kms_key.logs.policy).Statement : s
      if s.Sid == "CloudWatchLogsEncryptsLogGroups"
      && s.Principal.Service == "logs.us-east-1.amazonaws.com"
      && s.Condition.ArnLike["kms:EncryptionContext:aws:logs:arn"] == "arn:aws:logs:us-east-1:123456789012:log-group:*"
      && !contains(s.Action, "kms:*")
    ]) != null
    error_message = "CloudWatch Logs should use the key only for this account's log groups in this Region, with named actions."
  }
}

run "alerts_key_serves_cloudwatch_and_the_topic" {
  command = plan

  assert {
    condition     = [for s in jsondecode(aws_kms_key.alerts.policy).Statement : s.Sid] == ["EnableIAMPolicies", "CloudwatchPublishesAlerts", "SNSDeliversAlerts"]
    error_message = "The alerts key should allow IAM policies, CloudWatch alarms and SNS delivery."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_kms_key.alerts.policy).Statement :
      s.Condition.StringEquals["aws:SourceAccount"] == "123456789012" &&
      s.Condition.ArnLike["aws:SourceArn"] == "arn:aws:cloudwatch:us-east-1:123456789012:alarm:*"
      if s.Sid == "CloudwatchPublishesAlerts"
    ])
    error_message = "CloudWatch should use the key only for alarms in this account and Region."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_kms_key.alerts.policy).Statement : s
      if s.Sid == "SNSDeliversAlerts" && s.Condition.StringEquals["kms:EncryptionContext:aws:sns:topicArn"] == "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
    ]) != null
    error_message = "SNS should use the key only for the alert topic."
  }
}

run "topic_is_encrypted_and_admits_only_cloudwatch_over_tls" {
  command = plan

  assert {
    condition     = aws_sns_topic.alerts.name == "ac-demo-prod-use1-ai-alerts" && aws_sns_topic.alerts.kms_master_key_id == "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000000"
    error_message = "The topic should carry its name and the alerts key."
  }

  assert {
    condition     = [for s in jsondecode(aws_sns_topic_policy.alerts.policy).Statement : s.Sid] == ["CloudwatchPublishes", "DenyInsecureTransport"]
    error_message = "The topic policy should allow CloudWatch alarms and deny publishing without TLS."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_sns_topic_policy.alerts.policy).Statement : s
      if s.Sid == "CloudwatchPublishes" && s.Condition.ArnLike["aws:SourceArn"] == "arn:aws:cloudwatch:us-east-1:123456789012:alarm:*"
    ]) != null
    error_message = "CloudWatch should publish only for this account's alarms in this Region."
  }
}

run "resources_in_the_given_region" {
  command = plan

  variables {
    region = "us-west-2"
  }

  assert {
    condition = alltrue([
      aws_kms_key.data.region == "us-west-2",
      aws_kms_key.logs.region == "us-west-2",
      aws_kms_key.alerts.region == "us-west-2",
      aws_kms_alias.data.region == "us-west-2",
      aws_sns_topic.alerts.region == "us-west-2",
      aws_sns_topic_policy.alerts.region == "us-west-2",
      aws_cloudwatch_log_group.invocations.region == "us-west-2",
    ])
    error_message = "Every resource should be created in the given Region."
  }
}

run "invocation_log_group_keeps_90_days_under_the_logs_key" {
  command = plan

  assert {
    condition = (
      aws_cloudwatch_log_group.invocations.name == "/ac-demo-prod-use1/bedrock/model-invocations" &&
      aws_cloudwatch_log_group.invocations.retention_in_days == 90 &&
      aws_cloudwatch_log_group.invocations.kms_key_id == "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000000"
    )
    error_message = "The invocation log group should keep 90 days under the logs key."
  }
}

run "logging_role_trusts_bedrock_in_this_account_and_region_and_writes_only_the_invocation_stream" {
  command = plan

  variables {
    role_path                = "/ai/"
    permissions_boundary_arn = "arn:aws:iam::123456789012:policy/ai/boundary"
  }

  assert {
    condition = (
      jsondecode(aws_iam_role.invocation_logging.assume_role_policy).Statement[0].Principal.Service == "bedrock.amazonaws.com" &&
      jsondecode(aws_iam_role.invocation_logging.assume_role_policy).Statement[0].Condition.StringEquals["aws:SourceAccount"] == "123456789012" &&
      jsondecode(aws_iam_role.invocation_logging.assume_role_policy).Statement[0].Condition.ArnLike["aws:SourceArn"] == "arn:aws:bedrock:us-east-1:123456789012:*"
    )
    error_message = "Only Amazon Bedrock, for this account and Region, should assume the role."
  }

  assert {
    condition     = aws_iam_role.invocation_logging.path == "/ai/" && aws_iam_role.invocation_logging.permissions_boundary == "arn:aws:iam::123456789012:policy/ai/boundary"
    error_message = "The role should carry the given path and permissions boundary."
  }

  assert {
    condition = (
      jsondecode(aws_iam_role_policy.invocation_logging.policy).Statement[0].Action == ["logs:CreateLogStream", "logs:PutLogEvents"] &&
      jsondecode(aws_iam_role_policy.invocation_logging.policy).Statement[0].Resource == "arn:aws:logs:us-east-1:123456789012:log-group:/ac-demo-prod-use1/bedrock/model-invocations:log-stream:aws/bedrock/modelinvocations"
    )
    error_message = "The role should write only Bedrock's stream in the invocation log group."
  }

  assert {
    condition = (
      jsondecode(aws_iam_role_policy.invocation_logging.policy).Statement[1].Resource == aws_kms_key.logs.arn &&
      jsondecode(aws_iam_role_policy.invocation_logging.policy).Statement[1].Condition.StringEquals["kms:ViaService"] == "logs.us-east-1.amazonaws.com"
    )
    error_message = "The role should use only the logs key, and only through CloudWatch Logs in this Region."
  }

  assert {
    condition     = alltrue([for action in jsondecode(aws_iam_role_policy.invocation_logging.policy).Statement[1].Action : !strcontains(action, "*")])
    error_message = "The role's use of the logs key should name each action."
  }
}
