# The gateway's application logs, request and response bodies among them, go through
# CloudWatch's log delivery to a log group under the logs key, kept for the period set for
# logs that can hold content.

resource "aws_cloudwatch_log_group" "gateway" {
  #checkov:skip=CKV_AWS_338: logs with content are kept 90 days, not a year; see the README's exceptions
  name              = var.logs.log_group_name
  retention_in_days = var.logs.retention_in_days
  kms_key_id        = var.logs.logs_key_arn

  lifecycle {
    prevent_destroy = true
  }
}

# Scoped to the log group, so it doesn't use one of the account's ten Region-wide policies.
resource "aws_cloudwatch_log_resource_policy" "gateway" {
  resource_arn = aws_cloudwatch_log_group.gateway.arn

  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "LogDeliveryWritesGatewayLogs"
      Effect    = "Allow"
      Principal = { Service = "delivery.logs.amazonaws.com" }
      Action    = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource  = "${aws_cloudwatch_log_group.gateway.arn}:log-stream:*"
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account_id }
        ArnLike      = { "aws:SourceArn" = "arn:${local.partition}:logs:${local.region}:${local.account_id}:*" }
      }
    }]
  })
}

resource "aws_cloudwatch_log_delivery_source" "gateway" {
  name         = var.logs.delivery_name
  log_type     = "APPLICATION_LOGS"
  resource_arn = aws_bedrockagentcore_gateway.this.gateway_arn
}

resource "aws_cloudwatch_log_delivery_destination" "gateway" {
  name = var.logs.delivery_name

  delivery_destination_configuration {
    destination_resource_arn = aws_cloudwatch_log_group.gateway.arn
  }
}

resource "aws_cloudwatch_log_delivery" "gateway" {
  delivery_source_name     = aws_cloudwatch_log_delivery_source.gateway.name
  delivery_destination_arn = aws_cloudwatch_log_delivery_destination.gateway.arn

  depends_on = [aws_cloudwatch_log_resource_policy.gateway]
}
