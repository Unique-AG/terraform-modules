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
}

variables {
  names = {
    data_key_alias   = "kms-ac-demo-prod-use1-ai-data"
    logs_key_alias   = "kms-ac-demo-prod-use1-ai-logs"
    alerts_key_alias = "kms-ac-demo-prod-use1-ai-alerts"
    alerts_topic     = "ac-demo-prod-use1-ai-alerts"
  }
  alert_publishers = ["cloudwatch", "budgets"]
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

run "data_key_serves_invocation_logs_only_in_this_account_and_region" {
  command = plan

  assert {
    condition     = [for s in jsondecode(aws_kms_key.data.policy).Statement : s.Sid] == ["EnableIAMPolicies", "BedrockDeliversInvocationLogs", "LogDeliveryReadsGatewayData"]
    error_message = "The data key should allow IAM policies, Bedrock's log delivery and the gateway's log delivery, and nothing else."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_kms_key.data.policy).Statement : s
      if s.Sid == "LogDeliveryReadsGatewayData"
      && s.Principal.Service == "delivery.logs.amazonaws.com"
      && s.Condition.StringEquals["kms:EncryptionContext:SourceArn"] == "arn:aws:logs:us-east-1:123456789012:*"
    ]) != null
    error_message = "Log delivery should use the data key only for this account's deliveries in this Region."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_kms_key.data.policy).Statement : s
      if s.Sid == "BedrockDeliversInvocationLogs"
      && s.Principal.Service == "bedrock.amazonaws.com"
      && s.Action == "kms:GenerateDataKey"
      && s.Condition.StringEquals["aws:SourceAccount"] == "123456789012"
      && s.Condition.ArnLike["aws:SourceArn"] == "arn:aws:bedrock:us-east-1:123456789012:*"
    ]) != null
    error_message = "Bedrock should get only GenerateDataKey, for this account's Bedrock in this Region."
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

run "alerts_key_serves_the_publishers_and_the_topic" {
  command = plan

  assert {
    condition     = [for s in jsondecode(aws_kms_key.alerts.policy).Statement : s.Sid] == ["EnableIAMPolicies", "BudgetsPublishesAlerts", "CloudwatchPublishesAlerts", "SNSDeliversAlerts"]
    error_message = "The alerts key should allow IAM policies, each publisher and SNS delivery."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_kms_key.alerts.policy).Statement :
      s.Condition.StringEquals["aws:SourceAccount"] == "123456789012"
      if contains(["BudgetsPublishesAlerts", "CloudwatchPublishesAlerts"], s.Sid)
    ])
    error_message = "Each publisher should use the key only for this account."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_kms_key.alerts.policy).Statement : s
      if s.Sid == "SNSDeliversAlerts" && s.Condition.StringEquals["kms:EncryptionContext:aws:sns:topicArn"] == "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
    ]) != null
    error_message = "SNS should use the key only for the alert topic."
  }
}

run "topic_is_encrypted_and_admits_only_its_publishers_over_tls" {
  command = plan

  assert {
    condition     = aws_sns_topic.alerts.name == "ac-demo-prod-use1-ai-alerts" && aws_sns_topic.alerts.kms_master_key_id == "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000000"
    error_message = "The topic should carry its name and the alerts key."
  }

  assert {
    condition     = [for s in jsondecode(aws_sns_topic_policy.alerts.policy).Statement : s.Sid] == ["BudgetsPublishes", "CloudwatchPublishes", "DenyInsecureTransport"]
    error_message = "The topic policy should allow each publisher and deny publishing without TLS."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_sns_topic_policy.alerts.policy).Statement : s
      if s.Sid == "BudgetsPublishes" && s.Condition.ArnLike["aws:SourceArn"] == "arn:aws:budgets::123456789012:*" && s.Condition.StringEquals["aws:SourceAccount"] == "123456789012"
    ]) != null
    error_message = "Budgets should publish only for this account's budgets."
  }

  assert {
    condition = one([
      for s in jsondecode(aws_sns_topic_policy.alerts.policy).Statement : s
      if s.Sid == "CloudwatchPublishes" && s.Condition.ArnLike["aws:SourceArn"] == "arn:aws:cloudwatch:us-east-1:123456789012:alarm:*"
    ]) != null
    error_message = "CloudWatch should publish only for this account's alarms in this Region."
  }
}

run "only_cloudwatch_publishes_when_budgets_is_left_out" {
  command = plan

  variables {
    alert_publishers = ["cloudwatch"]
  }

  assert {
    condition     = [for s in jsondecode(aws_kms_key.alerts.policy).Statement : s.Sid] == ["EnableIAMPolicies", "CloudwatchPublishesAlerts", "SNSDeliversAlerts"]
    error_message = "The alerts key should name only the publishers given."
  }

  assert {
    condition     = [for s in jsondecode(aws_sns_topic_policy.alerts.policy).Statement : s.Sid] == ["CloudwatchPublishes", "DenyInsecureTransport"]
    error_message = "The topic policy should name only the publishers given."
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
    ])
    error_message = "Every resource should be created in the given Region."
  }
}
