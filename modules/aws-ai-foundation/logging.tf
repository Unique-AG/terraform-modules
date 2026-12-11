# The log group for model invocation records, under the logs key, and the role Amazon Bedrock
# writes to it with. The account's ai layer turns invocation logging on.

locals {
  # AWS fixes the log stream Bedrock writes to.
  invocation_log_stream = "aws/bedrock/modelinvocations"
}

resource "aws_cloudwatch_log_group" "invocations" {
  #checkov:skip=CKV_AWS_338: invocation logs are kept 90 days, not a year; see the README's exceptions
  region = var.region

  name              = var.names.invocation_log_group
  retention_in_days = var.invocation_log_retention_in_days
  kms_key_id        = aws_kms_key.logs.arn

  lifecycle {
    prevent_destroy = true
  }
}

# IAM is global, so each Region's call has a role of its own name.
resource "aws_iam_role" "invocation_logging" {
  name                 = var.names.invocation_logging_role
  description          = "Amazon Bedrock writes model invocation logs to this account's invocation log group in ${local.region}"
  path                 = var.role_path
  permissions_boundary = var.permissions_boundary_arn

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "BedrockInThisAccountAndRegion"
      Effect    = "Allow"
      Principal = { Service = "bedrock.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account_id }
        ArnLike      = { "aws:SourceArn" = "arn:${local.partition}:bedrock:${local.region}:${local.account_id}:*" }
      }
    }]
  })
}

resource "aws_iam_role_policy" "invocation_logging" {
  name = "write-invocation-logs"
  role = aws_iam_role.invocation_logging.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "WriteTheInvocationLogStream"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:${local.partition}:logs:${local.region}:${local.account_id}:log-group:${var.names.invocation_log_group}:log-stream:${local.invocation_log_stream}"
      },
      {
        # A caller writing to a log group under a customer managed key needs the key too,
        # through CloudWatch Logs only.
        Sid      = "UseTheLogsKeyThroughCloudWatchLogs"
        Effect   = "Allow"
        Action   = ["kms:Encrypt", "kms:ReEncrypt*", "kms:Decrypt", "kms:GenerateDataKey*", "kms:DescribeKey"]
        Resource = aws_kms_key.logs.arn
        Condition = {
          StringEquals = { "kms:ViaService" = "logs.${local.region}.amazonaws.com" }
        }
      },
    ]
  })
}
