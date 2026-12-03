# The base of an AI services account in one Region: a KMS key for each purpose and the
# account's alert topic. Later layers use the keys and publish to the topic; they don't
# change them.
#
# - data: client content: model invocation bodies over 100 KB and binary data in S3, and the
#   MCP gateway's data.
# - logs: log groups, the model invocation log group among them.
# - alerts: the alert topic.
#
# Each key policy lets IAM policies in this account grant the key's use, so a role in a
# later layer gets its key permissions from its own policy. AWS services that use a key
# for themselves are named in the key policy.

data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

data "aws_region" "current" {
  region = var.region
}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
  region     = data.aws_region.current.region

  # Built, not read from the topic, because the key it depends on names it.
  alerts_topic_arn = "arn:${local.partition}:sns:${local.region}:${local.account_id}:${var.names.alerts_topic}"

  administration = {
    Sid       = "EnableIAMPolicies"
    Effect    = "Allow"
    Principal = { AWS = "arn:${local.partition}:iam::${local.account_id}:root" }
    Action    = "kms:*"
    Resource  = "*"
  }

  # CloudWatch Logs uses the key a log group names. The encryption context holds the log
  # group's ARN, so only this account's log groups in this Region can use it.
  log_groups = {
    Sid       = "CloudWatchLogsEncryptsLogGroups"
    Effect    = "Allow"
    Principal = { Service = "logs.${local.region}.amazonaws.com" }
    Action = [
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:ReEncryptFrom",
      "kms:ReEncryptTo",
      "kms:GenerateDataKey",
      "kms:GenerateDataKeyWithoutPlaintext",
      "kms:DescribeKey",
    ]
    Resource = "*"
    Condition = {
      ArnLike = { "kms:EncryptionContext:aws:logs:arn" = "arn:${local.partition}:logs:${local.region}:${local.account_id}:log-group:*" }
    }
  }

  # Amazon Bedrock writes invocation logs to an SSE-KMS bucket with this key.
  invocation_log_delivery = {
    Sid       = "BedrockDeliversInvocationLogs"
    Effect    = "Allow"
    Principal = { Service = "bedrock.amazonaws.com" }
    Action    = "kms:GenerateDataKey"
    Resource  = "*"
    Condition = {
      StringEquals = { "aws:SourceAccount" = local.account_id }
      ArnLike      = { "aws:SourceArn" = "arn:${local.partition}:bedrock:${local.region}:${local.account_id}:*" }
    }
  }

  # An AgentCore gateway encrypted with the data key sends its logs through CloudWatch's log
  # delivery, which decrypts them to deliver them (AgentCore gateway encryption guide).
  gateway_log_delivery = {
    Sid       = "LogDeliveryReadsGatewayData"
    Effect    = "Allow"
    Principal = { Service = "delivery.logs.amazonaws.com" }
    Action    = ["kms:Decrypt", "kms:GenerateDataKey"]
    Resource  = "*"
    Condition = {
      StringEquals = { "kms:EncryptionContext:SourceArn" = "arn:${local.partition}:logs:${local.region}:${local.account_id}:*" }
    }
  }

  publisher_principals = {
    cloudwatch = "cloudwatch.amazonaws.com"
    budgets    = "budgets.amazonaws.com"
  }

  # A service that publishes to an encrypted topic needs the key. CloudWatch can't publish
  # to a topic under the AWS managed SNS key.
  alert_publishers_use_key = [for publisher in sort(tolist(var.alert_publishers)) : {
    Sid       = "${title(publisher)}PublishesAlerts"
    Effect    = "Allow"
    Principal = { Service = local.publisher_principals[publisher] }
    Action    = ["kms:Decrypt", "kms:GenerateDataKey"]
    Resource  = "*"
    Condition = {
      StringEquals = { "aws:SourceAccount" = local.account_id }
    }
  }]

  # SNS decrypts each message to deliver it to the topic's subscriptions.
  alert_delivery = {
    Sid       = "SNSDeliversAlerts"
    Effect    = "Allow"
    Principal = { Service = "sns.amazonaws.com" }
    Action    = ["kms:Decrypt", "kms:GenerateDataKey"]
    Resource  = "*"
    Condition = {
      StringEquals = { "kms:EncryptionContext:aws:sns:topicArn" = local.alerts_topic_arn }
    }
  }

  # Budgets publishes on behalf of a budget in this account. AWS fixes the budgets ARN
  # without a Region.
  publisher_source_arns = {
    cloudwatch = "arn:${local.partition}:cloudwatch:${local.region}:${local.account_id}:alarm:*"
    budgets    = "arn:${local.partition}:budgets::${local.account_id}:*"
  }
}

resource "aws_kms_key" "data" {
  region = var.region

  description             = "Encrypts the AI services account's client content: large model invocation bodies and the MCP gateway"
  deletion_window_in_days = var.key_deletion_window_in_days
  enable_key_rotation     = true

  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [local.administration, local.invocation_log_delivery, local.gateway_log_delivery]
  })

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "data" {
  region = var.region

  name          = "alias/${var.names.data_key_alias}"
  target_key_id = aws_kms_key.data.key_id
}

resource "aws_kms_key" "logs" {
  region = var.region

  description             = "Encrypts the AI services account's log groups, model invocation logs among them"
  deletion_window_in_days = var.key_deletion_window_in_days
  enable_key_rotation     = true

  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [local.administration, local.log_groups]
  })

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "logs" {
  region = var.region

  name          = "alias/${var.names.logs_key_alias}"
  target_key_id = aws_kms_key.logs.key_id
}

resource "aws_kms_key" "alerts" {
  region = var.region

  description             = "Encrypts the AI services account's alert topic"
  deletion_window_in_days = var.key_deletion_window_in_days
  enable_key_rotation     = true

  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = concat([local.administration], local.alert_publishers_use_key, [local.alert_delivery])
  })

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "alerts" {
  region = var.region

  name          = "alias/${var.names.alerts_key_alias}"
  target_key_id = aws_kms_key.alerts.key_id
}

resource "aws_sns_topic" "alerts" {
  region = var.region

  name              = var.names.alerts_topic
  kms_master_key_id = aws_kms_key.alerts.arn
}

resource "aws_sns_topic_policy" "alerts" {
  region = var.region

  arn = aws_sns_topic.alerts.arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [for publisher in sort(tolist(var.alert_publishers)) : {
        Sid       = "${title(publisher)}Publishes"
        Effect    = "Allow"
        Principal = { Service = local.publisher_principals[publisher] }
        Action    = "SNS:Publish"
        Resource  = aws_sns_topic.alerts.arn
        Condition = {
          StringEquals = { "aws:SourceAccount" = local.account_id }
          ArnLike      = { "aws:SourceArn" = local.publisher_source_arns[publisher] }
        }
      }],
      [{
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = { AWS = "*" }
        Action    = "SNS:Publish"
        Resource  = aws_sns_topic.alerts.arn
        Condition = {
          Bool = { "aws:SecureTransport" = "false" }
        }
      }]
    )
  })
}
