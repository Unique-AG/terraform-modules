output "oidc_provider_arn" {
  description = "ARN of the IAM OIDC provider for the caller's cluster"
  value       = aws_iam_openid_connect_provider.cluster.arn
}

output "oidc_issuer" {
  description = "The issuer as IAM keys its claims (without the scheme), for condition keys such as <issuer>:sub"
  value       = local.issuer
}

output "gateway_role_arn" {
  description = "ARN of the gateway role, for the model gateway's AWS_ROLE_ARN"
  value       = aws_iam_role.gateway.arn
}

output "gateway_role_name" {
  description = "Name of the gateway role, for a Budgets action that attaches a Deny to it"
  value       = aws_iam_role.gateway.name
}

output "search_role_arn" {
  description = "ARN of the search role, for the search proxy's AWS_ROLE_ARN"
  value       = aws_iam_role.search.arn
}

output "search_role_name" {
  description = "Name of the search role, for a Budgets action that attaches a Deny to it"
  value       = aws_iam_role.search.name
}
