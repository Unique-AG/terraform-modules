# thresholds sets how long a condition must last before it alarms. A Critical alarm also tells
# the topic when it's back to OK. CloudWatch passes over periods without data while it finds enough
# with data, so throttled periods with unthrottled ones between can count as in a row; see the README.

locals {
  canary_runs = var.thresholds.canary_periods == 1 ? "last run" : "last ${var.thresholds.canary_periods} runs"

  # Bedrock publishes a call that fails before it knows the model without ModelId, so each Region
  # also has an alarm over every call.
  server_error_alarms = merge(
    { for key, profile in local.profiles : key => {
      region          = profile.region
      name            = "${profile.name_prefix}-bedrock-${profile.name}-server-errors"
      calls           = "calls to ${profile.name}"
      dimensions      = { ModelId = profile.metric_model_id }
      alert_topic_arn = profile.alert_topic_arn
    } },
    { for region, config in local.canary_regions : region => {
      region          = region
      name            = "${config.name_prefix}-bedrock-server-errors"
      calls           = "all Amazon Bedrock calls in ${region}"
      dimensions      = {}
      alert_topic_arn = config.alert_topic_arn
    } },
  )

  quota_levels = {
    warning  = { severity = "Warning", percent = 80, critical = false }
    critical = { severity = "Critical", percent = 95, critical = true }
  }

  quota_alarms = merge([
    for key, quota in local.quotas : {
      for level, settings in local.quota_levels : "${key}/${level}" => merge(settings, { quota = key })
    }
  ]...)

  # Web Search publishes under dimension sets AWS doesn't document, so its alarms query every
  # series of the operation.
  web_search_query = "FROM \"${local.agentcore_namespace}\" WHERE Operation = 'InvokeWebSearch'"

  web_search_alarms = merge([
    for region, config in local.web_search_regions : {
      "${region}/errors" = {
        region      = region
        name        = "${config.name_prefix}-web-search-errors"
        description = "Critical: Web Search calls failed with a server error"
        query       = "SELECT SUM(SystemErrors) ${local.web_search_query}"
        threshold   = var.thresholds.agentcore_errors
        comparison  = "GreaterThanOrEqualToThreshold"
        critical    = true
      }
      "${region}/throttles" = {
        region      = region
        name        = "${config.name_prefix}-web-search-throttles"
        description = "Critical: Web Search calls were throttled"
        query       = "SELECT SUM(Throttles) ${local.web_search_query}"
        threshold   = var.thresholds.agentcore_errors
        comparison  = "GreaterThanOrEqualToThreshold"
        critical    = true
      }
      "${region}/slow" = {
        region      = region
        name        = "${config.name_prefix}-web-search-slow"
        description = "Warning: Web Search calls took longer than ${config.web_search.latency_target_ms} ms on average"
        query       = "SELECT AVG(Latency) ${local.web_search_query}"
        threshold   = config.web_search.latency_target_ms
        comparison  = "GreaterThanThreshold"
        critical    = false
      }
    }
  ]...)

  gateway_alarm_kinds = {
    errors = {
      metric_name = "SystemErrors"
      description = "Critical: requests failed with a server error, the gateway's or a target's"
      periods     = var.thresholds.sustained_periods
      threshold   = var.thresholds.agentcore_errors
      comparison  = "GreaterThanOrEqualToThreshold"
      critical    = true
    }
    throttles = {
      metric_name = "Throttles"
      description = "Critical: requests were throttled by the gateway's rate limits or a quota"
      periods     = var.thresholds.sustained_periods
      threshold   = var.thresholds.agentcore_errors
      comparison  = "GreaterThanOrEqualToThreshold"
      critical    = true
    }
    rejections = {
      metric_name = "UserErrors"
      description = "Warning: more requests than usual were rejected, by the authorizer or as invalid"
      periods     = 1
      threshold   = var.thresholds.gateway_rejections
      comparison  = "GreaterThanThreshold"
      critical    = false
    }
  }

  gateway_alarms = merge([
    for key, gateway in local.gateways : {
      for kind, settings in local.gateway_alarm_kinds : "${key}/${kind}" => merge(settings, { gateway = key, kind = kind })
    }
  ]...)
}

# Canary

resource "aws_cloudwatch_metric_alarm" "canary_failing" {
  for_each = local.profiles

  region = each.value.region

  alarm_name        = "${each.value.name_prefix}-canary-${each.value.name}-failing"
  alarm_description = "Critical: the canary's ${local.canary_runs} calling ${each.value.name} failed, or it stopped reporting"
  namespace         = var.canary.metric_namespace
  metric_name       = "Success"
  dimensions        = { Profile = each.value.name }
  statistic         = "Minimum"
  period            = local.five_minutes

  evaluation_periods  = var.thresholds.canary_periods
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  # CloudWatch first looks back for older results, so a canary that stops reporting alarms a few
  # periods later than one that fails.
  treat_missing_data = "breaching"
  alarm_actions      = [each.value.alert_topic_arn]
  ok_actions         = [each.value.alert_topic_arn]
}

resource "aws_cloudwatch_metric_alarm" "canary_slow" {
  for_each = local.profiles

  region = each.value.region

  alarm_name        = "${each.value.name_prefix}-canary-${each.value.name}-slow"
  alarm_description = "Warning: the canary's ${local.canary_runs} calling ${each.value.name} took longer than ${each.value.latency_target_ms} ms"
  namespace         = var.canary.metric_namespace
  metric_name       = "Latency"
  dimensions        = { Profile = each.value.name }
  statistic         = "Maximum"
  period            = local.five_minutes

  evaluation_periods  = var.thresholds.canary_periods
  threshold           = each.value.latency_target_ms
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [each.value.alert_topic_arn]
}

# Amazon Bedrock, per profile, with server errors also per Region

resource "aws_cloudwatch_metric_alarm" "bedrock_server_errors" {
  for_each = local.server_error_alarms

  region = each.value.region

  alarm_name          = each.value.name
  alarm_description   = "Critical: more than ${var.thresholds.bedrock_server_error_percent}% of ${each.value.calls} failed with a server error"
  evaluation_periods  = var.thresholds.sustained_periods
  threshold           = var.thresholds.bedrock_server_error_percent
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [each.value.alert_topic_arn]
  ok_actions          = [each.value.alert_topic_arn]

  # Invocations counts the calls that failed too.
  metric_query {
    id          = "rate"
    expression  = "IF(invocations > 0, 100 * errors / invocations, 0)"
    label       = "Server errors (%)"
    return_data = true
  }

  metric_query {
    id = "invocations"

    metric {
      namespace   = local.bedrock_namespace
      metric_name = "Invocations"
      dimensions  = each.value.dimensions
      period      = local.five_minutes
      stat        = "Sum"
    }
  }

  metric_query {
    id = "errors"

    metric {
      namespace   = local.bedrock_namespace
      metric_name = "InvocationServerErrors"
      dimensions  = each.value.dimensions
      period      = local.five_minutes
      stat        = "Sum"
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "bedrock_throttles" {
  for_each = local.profiles

  region = each.value.region

  alarm_name        = "${each.value.name_prefix}-bedrock-${each.value.name}-throttles"
  alarm_description = "Critical: calls to ${each.value.name} were throttled in ${var.thresholds.sustained_periods} periods of 5 minutes in a row, leaving out periods without data"
  namespace         = local.bedrock_namespace
  metric_name       = "InvocationThrottles"
  dimensions        = { ModelId = each.value.metric_model_id }
  statistic         = "Sum"
  period            = local.five_minutes

  evaluation_periods  = var.thresholds.sustained_periods
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [each.value.alert_topic_arn]
  ok_actions          = [each.value.alert_topic_arn]
}

resource "aws_cloudwatch_metric_alarm" "bedrock_latency" {
  for_each = local.profiles

  region = each.value.region

  alarm_name         = "${each.value.name_prefix}-bedrock-${each.value.name}-latency"
  alarm_description  = "Warning: the 95th percentile of calls to ${each.value.name} took longer than ${each.value.bedrock_latency_target_ms} ms"
  namespace          = local.bedrock_namespace
  metric_name        = "InvocationLatency"
  dimensions         = { ModelId = each.value.metric_model_id }
  extended_statistic = "p95"
  period             = local.five_minutes

  evaluation_periods  = var.thresholds.sustained_periods
  threshold           = each.value.bedrock_latency_target_ms
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [each.value.alert_topic_arn]
}

# Quotas, at 80% and 95% of their current value

data "aws_servicequotas_service_quota" "watched" {
  for_each = local.quotas

  region = each.value.region

  service_code = each.value.service_code
  quota_code   = each.value.quota_code
}

# Usage is the sum per minute of the quota's metrics, per second for a quota counted per second.
# A quota raised later moves the thresholds at the next apply.
resource "aws_cloudwatch_metric_alarm" "quota" {
  for_each = local.quota_alarms

  region = local.quotas[each.value.quota].region

  alarm_name          = "${local.quotas[each.value.quota].name_prefix}-quota-${local.quotas[each.value.quota].name}-${each.value.percent}"
  alarm_description   = "${each.value.severity}: usage of quota ${local.quotas[each.value.quota].quota_code} (${local.quotas[each.value.quota].service_code}) reached ${each.value.percent}% of its value"
  evaluation_periods  = var.thresholds.quota_periods
  datapoints_to_alarm = var.thresholds.quota_datapoints_to_alarm
  threshold           = data.aws_servicequotas_service_quota.watched[each.value.quota].value * each.value.percent / 100
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [local.quotas[each.value.quota].alert_topic_arn]
  ok_actions          = each.value.critical ? [local.quotas[each.value.quota].alert_topic_arn] : []

  metric_query {
    id          = "usage"
    expression  = "SUM([${join(", ", [for index in range(length(local.quotas[each.value.quota].usage)) : "FILL(m${index}, 0)"])}])${local.quotas[each.value.quota].per == "second" ? " / 60" : ""}"
    label       = "Usage per ${local.quotas[each.value.quota].per}"
    return_data = true
  }

  dynamic "metric_query" {
    for_each = local.quotas[each.value.quota].usage

    content {
      id = "m${metric_query.key}"

      metric {
        namespace   = metric_query.value.namespace
        metric_name = metric_query.value.metric_name
        dimensions  = metric_query.value.dimensions
        period      = 60
        stat        = "Sum"
      }
    }
  }
}

# AgentCore Web Search

resource "aws_cloudwatch_metric_alarm" "web_search" {
  for_each = local.web_search_alarms

  region = each.value.region

  alarm_name          = each.value.name
  alarm_description   = each.value.description
  evaluation_periods  = var.thresholds.sustained_periods
  threshold           = each.value.threshold
  comparison_operator = each.value.comparison
  treat_missing_data  = "notBreaching"
  alarm_actions       = [local.web_search_regions[each.value.region].alert_topic_arn]
  ok_actions          = each.value.critical ? [local.web_search_regions[each.value.region].alert_topic_arn] : []

  metric_query {
    id          = "q"
    expression  = each.value.query
    period      = local.five_minutes
    return_data = true
  }
}

# MCP gateways, by the gateway's ARN

resource "aws_cloudwatch_metric_alarm" "gateway" {
  for_each = local.gateway_alarms

  region = local.gateways[each.value.gateway].region

  alarm_name        = "${local.gateways[each.value.gateway].name_prefix}-gateway-${local.gateways[each.value.gateway].name}-${each.value.kind}"
  alarm_description = "${each.value.description}: MCP gateway ${local.gateways[each.value.gateway].name}"
  namespace         = local.agentcore_namespace
  metric_name       = each.value.metric_name
  dimensions        = { Resource = local.gateways[each.value.gateway].arn }
  statistic         = "Sum"
  period            = local.five_minutes

  evaluation_periods  = each.value.periods
  threshold           = each.value.threshold
  comparison_operator = each.value.comparison
  treat_missing_data  = "notBreaching"
  alarm_actions       = [local.gateways[each.value.gateway].alert_topic_arn]
  ok_actions          = each.value.critical ? [local.gateways[each.value.gateway].alert_topic_arn] : []
}
