# The account's dashboard: for each source Region, its alarms, then the canary, Amazon Bedrock
# per profile, the watched quotas, Web Search and the MCP gateways.

locals {
  region_alarm_arns = {
    for region in keys(var.regions) : region => sort(concat(
      [for key, alarm in aws_cloudwatch_metric_alarm.canary_failing : alarm.arn if local.profiles[key].region == region],
      [for key, alarm in aws_cloudwatch_metric_alarm.canary_slow : alarm.arn if local.profiles[key].region == region],
      [for key, alarm in aws_cloudwatch_metric_alarm.bedrock_server_errors : alarm.arn if local.profiles[key].region == region],
      [for key, alarm in aws_cloudwatch_metric_alarm.bedrock_throttles : alarm.arn if local.profiles[key].region == region],
      [for key, alarm in aws_cloudwatch_metric_alarm.bedrock_latency : alarm.arn if local.profiles[key].region == region],
      [for key, alarm in aws_cloudwatch_metric_alarm.quota : alarm.arn if local.quotas[local.quota_alarms[key].quota].region == region],
      [for key, alarm in aws_cloudwatch_metric_alarm.web_search : alarm.arn if local.web_search_alarms[key].region == region],
      [for key, alarm in aws_cloudwatch_metric_alarm.gateway : alarm.arn if local.gateways[local.gateway_alarms[key].gateway].region == region],
    ))
  }

  profile_widgets = {
    for region, config in var.regions : region => [for widget in [
      {
        type   = "metric"
        width  = 12
        height = 6
        properties = {
          title   = "Canary: success"
          region  = region
          view    = "timeSeries"
          stat    = "Minimum"
          period  = local.five_minutes
          yAxis   = { left = { min = 0, max = 1 } }
          metrics = [for name in sort(keys(config.profiles)) : [var.canary.metric_namespace, "Success", "Profile", name, { label = name }]]
        }
      },
      {
        type   = "metric"
        width  = 12
        height = 6
        properties = {
          title   = "Canary: latency (ms)"
          region  = region
          view    = "timeSeries"
          stat    = "Maximum"
          period  = local.five_minutes
          metrics = [for name in sort(keys(config.profiles)) : [var.canary.metric_namespace, "Latency", "Profile", name, { label = name }]]
        }
      },
      {
        type   = "metric"
        width  = 12
        height = 6
        properties = {
          title  = "Amazon Bedrock: calls, server errors and throttles"
          region = region
          view   = "timeSeries"
          stat   = "Sum"
          period = local.five_minutes
          metrics = [
            for pair in setproduct(sort(keys(config.profiles)), ["Invocations", "InvocationServerErrors", "InvocationThrottles"]) :
            [local.bedrock_namespace, pair[1], "ModelId", local.profiles["${region}/${pair[0]}"].metric_model_id, { label = "${pair[0]} ${pair[1]}" }]
          ]
        }
      },
      {
        type   = "metric"
        width  = 12
        height = 6
        properties = {
          title   = "Amazon Bedrock: latency p95 (ms)"
          region  = region
          view    = "timeSeries"
          stat    = "p95"
          period  = local.five_minutes
          metrics = [for name in sort(keys(config.profiles)) : [local.bedrock_namespace, "InvocationLatency", "ModelId", local.profiles["${region}/${name}"].metric_model_id, { label = name }]]
        }
      },
      {
        type   = "metric"
        width  = 24
        height = 6
        properties = {
          title  = "Amazon Bedrock: tokens"
          region = region
          view   = "timeSeries"
          stat   = "Sum"
          period = local.five_minutes
          metrics = [
            for pair in setproduct(sort(keys(config.profiles)), ["InputTokenCount", "OutputTokenCount"]) :
            [local.bedrock_namespace, pair[1], "ModelId", local.profiles["${region}/${pair[0]}"].metric_model_id, { label = "${pair[0]} ${pair[1]}" }]
          ]
        }
      },
    ] : widget if length(config.profiles) > 0]
  }

  # Each quota's usage as its alarms compute it, against the quota's value.
  quota_widgets = {
    for region, config in var.regions : region => [
      for name in sort(keys(config.quotas)) : {
        type   = "metric"
        width  = 12
        height = 6
        properties = {
          title  = "Quota ${name}: usage per ${config.quotas[name].per}"
          region = region
          view   = "timeSeries"
          period = 60
          metrics = concat(
            [[{
              expression = "SUM([${join(", ", [for index in range(length(config.quotas[name].usage)) : "FILL(m${index}, 0)"])}])${config.quotas[name].per == "second" ? " / 60" : ""}"
              label      = name
              id         = "usage"
            }]],
            [
              for index, usage in config.quotas[name].usage :
              concat([usage.namespace, usage.metric_name], flatten([for key in sort(keys(usage.dimensions)) : [key, usage.dimensions[key]]]), [{ id = "m${index}", stat = "Sum", visible = false }])
            ],
          )
          annotations = {
            horizontal = [{ label = "Quota", value = data.aws_servicequotas_service_quota.watched["${region}/${name}"].value }]
          }
        }
      }
    ]
  }

  web_search_widgets = {
    for region, config in var.regions : region => [for widget in [
      {
        type   = "metric"
        width  = 12
        height = 6
        properties = {
          title  = "Web Search: calls, server errors and throttles"
          region = region
          view   = "timeSeries"
          period = local.five_minutes
          metrics = [
            for metric in ["Invocations", "SystemErrors", "Throttles"] :
            [{ expression = "SELECT SUM(${metric}) ${local.web_search_query}", label = metric, id = lower(metric) }]
          ]
        }
      },
      {
        type   = "metric"
        width  = 12
        height = 6
        properties = {
          title   = "Web Search: average latency (ms)"
          region  = region
          view    = "timeSeries"
          period  = local.five_minutes
          metrics = [[{ expression = "SELECT AVG(Latency) ${local.web_search_query}", label = "Latency", id = "latency" }]]
        }
      },
    ] : widget if config.web_search != null]
  }

  gateway_widgets = {
    for region, config in var.regions : region => [for widget in [
      {
        type   = "metric"
        width  = 24
        height = 6
        properties = {
          title  = "MCP gateways: requests, server errors, throttles and rejections"
          region = region
          view   = "timeSeries"
          stat   = "Sum"
          period = local.five_minutes
          metrics = [
            for pair in setproduct(sort(keys(config.gateways)), ["Invocations", "SystemErrors", "Throttles", "UserErrors"]) :
            [local.agentcore_namespace, pair[1], "Resource", config.gateways[pair[0]], { label = "${pair[0]} ${pair[1]}" }]
          ]
        }
      },
    ] : widget if length(config.gateways) > 0]
  }

  dashboard_widgets = flatten([
    for region in sort(keys(var.regions)) : concat(
      [{ type = "text", width = 24, height = 1, properties = { markdown = "## ${region}" } }],
      [for alarms in [local.region_alarm_arns[region]] : {
        type       = "alarm"
        width      = 24
        height     = 4
        properties = { title = "Alarms", alarms = alarms }
      } if length(alarms) > 0],
      local.profile_widgets[region],
      local.quota_widgets[region],
      local.web_search_widgets[region],
      local.gateway_widgets[region],
    )
  ])
}

resource "aws_cloudwatch_dashboard" "this" {
  dashboard_name = var.dashboard_name
  dashboard_body = jsonencode({ widgets = local.dashboard_widgets })
}
