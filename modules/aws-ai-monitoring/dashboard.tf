# The account's dashboard: for each source Region, its alarms, then the canary, Amazon Bedrock
# per profile, the watched quotas, Web Search and the MCP gateways.

locals {
  region_alarm_arns = {
    for region in keys(var.regions) : region => sort(concat(
      [for key, alarm in aws_cloudwatch_metric_alarm.canary_failing : alarm.arn if local.profiles[key].region == region],
      [for key, alarm in aws_cloudwatch_metric_alarm.canary_slow : alarm.arn if local.profiles[key].region == region],
      [for key, alarm in aws_cloudwatch_metric_alarm.bedrock_server_errors : alarm.arn if local.server_error_alarms[key].region == region],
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
          title  = "Amazon Bedrock: calls, errors and throttles"
          region = region
          view   = "timeSeries"
          stat   = "Sum"
          period = local.five_minutes
          # Client errors include calls refused over a quota, which aren't counted as throttles.
          metrics = concat(
            [
              for pair in setproduct(sort(keys(config.profiles)), ["Invocations", "InvocationServerErrors", "InvocationClientErrors", "InvocationThrottles"]) :
              [local.bedrock_namespace, pair[1], "ModelId", local.profiles["${region}/${pair[0]}"].metric_model_id, { label = "${pair[0]} ${pair[1]}" }]
            ],
            [
              for metric in ["InvocationServerErrors", "InvocationClientErrors"] :
              [local.bedrock_namespace, metric, { label = "All calls ${metric}" }]
            ],
          )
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

  # Each quota's usage as its alarms compute it, against the quota's value. Dividing by the period keeps
  # it per minute or second when CloudWatch widens the period for a long time range.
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
              expression = "SUM([${join(", ", [for index in range(length(config.quotas[name].usage)) : "FILL(m${index}, 0)"])}]) ${config.quotas[name].per == "second" ? "/ PERIOD(m0)" : "* 60 / PERIOD(m0)"}"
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

  # A widget can hold only one Metrics Insights query, so each Web Search series has its own.
  web_search_widgets = {
    for region, config in var.regions : region => [
      for series in [
        { title = "calls", select = "SUM(Invocations)" },
        { title = "server errors", select = "SUM(SystemErrors)" },
        { title = "throttles", select = "SUM(Throttles)" },
        { title = "average latency (ms)", select = "AVG(Latency)" },
        ] : {
        type   = "metric"
        width  = 6
        height = 6
        properties = {
          title   = "Web Search: ${series.title}"
          region  = region
          view    = "timeSeries"
          period  = local.five_minutes
          metrics = [[{ expression = "SELECT ${series.select} ${local.web_search_query}", label = series.title, id = "query" }]]
        }
      } if config.web_search != null
    ]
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
      # An alarm widget holds at most 100 alarms.
      [for alarms in chunklist(local.region_alarm_arns[region], 100) : {
        type       = "alarm"
        width      = 24
        height     = 4
        properties = { title = "Alarms", alarms = alarms }
      }],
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
