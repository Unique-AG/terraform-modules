output "region" {
  description = "Region of the keys and the topic"
  value       = local.region
}

output "data_key_arn" {
  description = "ARN of the key for client content: the MCP gateway"
  value       = aws_kms_key.data.arn
}

output "logs_key_arn" {
  description = "ARN of the key for log groups: model invocation logs and the canary's"
  value       = aws_kms_key.logs.arn
}

output "alerts_key_arn" {
  description = "ARN of the key that encrypts the alert topic"
  value       = aws_kms_key.alerts.arn
}

output "alerts_topic_arn" {
  description = "ARN of the account's alert topic in this Region, for alarm notifications"
  value       = aws_sns_topic.alerts.arn
}

output "invocation_log_group_name" {
  description = "Name of the invocation log group, for the ai layer's invocation logging setting"
  value       = aws_cloudwatch_log_group.invocations.name
}

output "invocation_log_group_arn" {
  description = "ARN of the invocation log group"
  value       = aws_cloudwatch_log_group.invocations.arn
}

output "invocation_logging_role_arn" {
  description = "ARN of the role Amazon Bedrock writes invocation logs with, for the ai layer's invocation logging setting"
  value       = aws_iam_role.invocation_logging.arn
}
