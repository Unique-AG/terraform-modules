output "gateway_arn" {
  description = "ARN of the MCP gateway"
  value       = aws_bedrockagentcore_gateway.this.gateway_arn
}

output "gateway_id" {
  description = "ID of the MCP gateway, for its metrics and alarms"
  value       = aws_bedrockagentcore_gateway.this.gateway_id
}

output "gateway_url" {
  description = "URL of the MCP gateway, for MCP Hub's server entry and node-chat's MCP_ALLOWED_ENDPOINTS"
  value       = aws_bedrockagentcore_gateway.this.gateway_url
}

output "service_role_arn" {
  description = "ARN of the gateway's service role, for a hard spend limit's stop_role_arns"
  value       = aws_iam_role.service.arn
}

output "service_role_name" {
  description = "Name of the gateway's service role"
  value       = aws_iam_role.service.name
}

output "log_group_arn" {
  description = "ARN of the gateway's log group, for the daily log delivery check"
  value       = aws_cloudwatch_log_group.gateway.arn
}

output "target_ids" {
  description = "ID of each target, by target name"
  value       = { for name, target in aws_bedrockagentcore_gateway_target.this : name => target.target_id }
}
