output "inference_profile_arns" {
  description = "ARN of each application inference profile, by Region and profile name, for the model gateway's model list and the canary"
  value = {
    for region in keys(var.regions) : region => {
      for key, profile in local.profiles : profile.name => aws_bedrock_inference_profile.this[key].arn
      if profile.region == region
    }
  }
}

output "inference_profile_ids" {
  description = "ID of each application inference profile, by Region and profile name, for the monitoring module's metric_model_id"
  value = {
    for region in keys(var.regions) : region => {
      for key, profile in local.profiles : profile.name => aws_bedrock_inference_profile.this[key].id
      if profile.region == region
    }
  }
}

output "quota_values" {
  description = "Quota value requested for each request, by Region and label: quota_headroom times the expected peak, rounded up"
  value       = { for key, request in local.quota_requests : key => request.value }
}
