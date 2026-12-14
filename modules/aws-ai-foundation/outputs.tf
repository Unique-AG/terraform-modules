output "region" {
  description = "Region of the keys and the topic"
  value       = local.region
}

output "data_key_arn" {
  description = "ARN of the key for client content: the bucket for large model invocation bodies and the MCP gateway"
  value       = aws_kms_key.data.arn
}

output "logs_key_arn" {
  description = "ARN of the key for log groups: model invocation logs, the gateways' and the canary's"
  value       = aws_kms_key.logs.arn
}

output "alerts_key_arn" {
  description = "ARN of the key that encrypts the alert topic"
  value       = aws_kms_key.alerts.arn
}

output "alerts_topic_arn" {
  description = "ARN of the account's alert topic in this Region, for alarm and budget notifications"
  value       = aws_sns_topic.alerts.arn
}
