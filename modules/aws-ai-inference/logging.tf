# Model invocation logging in each source Region, metadata only: each call's time, request ID,
# model, caller and token counts go to a log group under the logs key. No prompt, answer or
# other content is logged.

locals {
  # AWS fixes the log stream Bedrock writes to.
  invocation_log_stream = "aws/bedrock/modelinvocations"

  bedrock_source_arns = [for region in keys(var.regions) : "arn:${local.partition}:bedrock:${region}:${local.account_id}:*"]
}

resource "aws_cloudwatch_log_group" "invocations" {
  #checkov:skip=CKV_AWS_338: invocation logs are kept 90 days, not a year; see the README's exceptions
  for_each = var.regions

  region = each.key

  name              = each.value.invocation_log_group_name
  retention_in_days = var.invocation_log_retention_in_days
  kms_key_id        = each.value.logs_key_arn

  lifecycle {
    prevent_destroy = true
  }
}

# One role for every source Region: IAM is global.
resource "aws_iam_role" "invocation_logging" {
  name                 = var.invocation_logging_role_name
  description          = "Amazon Bedrock writes model invocation logs to this account's invocation log groups"
  path                 = var.role_path
  permissions_boundary = var.permissions_boundary_arn

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "BedrockInThisAccount"
      Effect    = "Allow"
      Principal = { Service = "bedrock.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account_id }
        ArnLike      = { "aws:SourceArn" = local.bedrock_source_arns }
      }
    }]
  })
}

resource "aws_iam_role_policy" "invocation_logging" {
  name = "write-invocation-logs"
  role = aws_iam_role.invocation_logging.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "WriteInvocationLogStreams"
      Effect = "Allow"
      Action = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource = [
        for region, settings in var.regions :
        "arn:${local.partition}:logs:${region}:${local.account_id}:log-group:${settings.invocation_log_group_name}:log-stream:${local.invocation_log_stream}"
      ]
    }]
  })
}

resource "aws_bedrock_model_invocation_logging_configuration" "this" {
  for_each = var.regions

  region = each.key

  logging_config {
    # No data type, so records carry no request or response body. The provider has no setting
    # for audio data, which AWS includes only when it is set.
    text_data_delivery_enabled      = false
    image_data_delivery_enabled     = false
    embedding_data_delivery_enabled = false
    video_data_delivery_enabled     = false

    cloudwatch_config {
      log_group_name = aws_cloudwatch_log_group.invocations[each.key].name
      role_arn       = aws_iam_role.invocation_logging.arn
    }
  }

  depends_on = [aws_iam_role_policy.invocation_logging]
}
