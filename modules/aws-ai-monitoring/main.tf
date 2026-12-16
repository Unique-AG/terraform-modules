# Monitoring of an AI services account. Every alarm goes to its Region's alert topic, and its
# description starts with its severity: Critical or Warning.

data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition

  profiles = merge([
    for region, config in var.regions : {
      for name, profile in config.profiles : "${region}/${name}" => merge(profile, {
        region                    = region
        name                      = name
        name_prefix               = config.name_prefix
        alert_topic_arn           = config.alert_topic_arn
        metric_model_id           = coalesce(profile.metric_model_id, split("/", profile.arn)[1])
        bedrock_latency_target_ms = coalesce(profile.bedrock_latency_target_ms, profile.latency_target_ms)
      })
    }
  ]...)

  canary_regions = { for region, config in var.regions : region => config if length(config.profiles) > 0 }

  quotas = merge([
    for region, config in var.regions : {
      for name, quota in config.quotas : "${region}/${name}" => merge(quota, {
        region          = region
        name            = name
        name_prefix     = config.name_prefix
        alert_topic_arn = config.alert_topic_arn
      })
    }
  ]...)

  gateways = merge([
    for region, config in var.regions : {
      for name, arn in config.gateways : "${region}/${name}" => {
        region          = region
        name            = name
        arn             = arn
        name_prefix     = config.name_prefix
        alert_topic_arn = config.alert_topic_arn
      }
    }
  ]...)

  web_search_regions  = { for region, config in var.regions : region => config if config.web_search != null }
  data_event_regions  = { for region, config in var.regions : region => config.data_events if config.data_events != null }
  alert_topic_arns    = sort(distinct([for config in values(var.regions) : config.alert_topic_arn]))
  slack               = var.slack != null
  five_minutes        = 300
  bedrock_namespace   = "AWS/Bedrock"
  agentcore_namespace = "AWS/Bedrock-AgentCore"
}
