output "canary_role_arn" {
  description = "ARN of the canary's role, the account's second named invoker of models, to exempt from any hard spend limit"
  value       = aws_iam_role.canary.arn
}

output "canary_function_arns" {
  description = "ARN of the canary function in each Region that has profiles"
  value       = { for region, function in aws_lambda_function.canary : region => function.arn }
}

output "alarm_arns" {
  description = "ARN of every alarm, by Region"
  value       = local.region_alarm_arns
}

output "dashboard_arn" {
  description = "ARN of the account's dashboard"
  value       = aws_cloudwatch_dashboard.this.dashboard_arn
}
