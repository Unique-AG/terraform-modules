output "inference_profile_arns" {
  description = "ARN of each application inference profile, by Region and profile name, for the model gateway's model list and the canary"
  value = {
    for region in keys(var.regions) : region => {
      for key, profile in local.profiles : profile.name => aws_bedrock_inference_profile.this[key].arn
      if profile.region == region
    }
  }
}

output "invocation_log_group_arns" {
  description = "ARN of the invocation log group in each Region, for the daily log delivery check"
  value       = { for region, log_group in aws_cloudwatch_log_group.invocations : region => log_group.arn }
}

output "invocation_log_bucket_arns" {
  description = "ARN of the bucket for large invocation bodies in each Region"
  value       = { for region, bucket in aws_s3_bucket.invocation_bodies : region => bucket.arn }
}

output "invocation_logging_role_arn" {
  description = "ARN of the role Amazon Bedrock assumes to write invocation logs"
  value       = aws_iam_role.invocation_logging.arn
}

output "quota_values" {
  description = "Quota value requested for each request, by Region and label"
  value       = { for key, quota in aws_servicequotas_service_quota.this : key => quota.value }
}

output "budget_name" {
  description = "Name of the account's budget"
  value       = aws_budgets_budget.account.name
}

output "budget_stop_policy_arn" {
  description = "ARN of the Deny policy a hard spend limit attaches, or null for a soft one"
  value       = one(aws_iam_policy.budget_stop[*].arn)
}

output "budget_stop_role_arn" {
  description = "ARN of the role AWS Budgets assumes to attach the Deny, or null for a soft spend limit"
  value       = one(aws_iam_role.budget_stop[*].arn)
}
