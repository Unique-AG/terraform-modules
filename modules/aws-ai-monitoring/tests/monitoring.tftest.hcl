mock_provider "aws" {
  override_during = plan

  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }

  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }

  mock_data "aws_servicequotas_service_quota" {
    defaults = { value = 1000 }
  }

  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/ai/iam-ac-demo-prod-use1-ai-role" }
  }

  mock_resource "aws_iam_policy" {
    defaults = { arn = "arn:aws:iam::123456789012:policy/ai/iam-ac-demo-prod-use1-ai-chatbot-notifications" }
  }

  mock_resource "aws_lambda_function" {
    defaults = { arn = "arn:aws:lambda:us-east-1:123456789012:function:ac-demo-prod-use1-ai-canary" }
  }

  mock_resource "aws_cloudwatch_event_rule" {
    defaults = { arn = "arn:aws:events:us-east-1:123456789012:rule/ac-demo-prod-use1-ai-canary-nova-pro" }
  }

  mock_resource "aws_cloudwatch_metric_alarm" {
    defaults = { arn = "arn:aws:cloudwatch:us-east-1:123456789012:alarm:ac-demo-prod-use1-ai-alarm" }
  }
}

mock_provider "archive" {}

variables {
  regions = {
    "us-east-1" = {
      name_prefix     = "ac-demo-prod-use1-ai"
      alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
      logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
      profiles = {
        nova-pro = {
          arn               = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh"
          metric_model_id   = "abcd1234efgh"
          latency_target_ms = 5000
        }
        titan-embed = {
          arn               = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/ijkl5678mnop"
          metric_model_id   = "amazon.titan-embed-text-v2:0"
          request_body      = "{\"inputText\": \"ok\"}"
          latency_target_ms = 2000
        }
      }
      quotas = {
        nova-pro-tokens = {
          service_code = "bedrock"
          quota_code   = "L-0000000A"
          usage = [{
            namespace   = "AWS/Bedrock"
            metric_name = "EstimatedTPMQuotaUsage"
            dimensions  = { ModelId = "abcd1234efgh" }
          }]
        }
        web-search-requests = {
          service_code = "bedrock-agentcore"
          quota_code   = "L-0000000B"
          per          = "second"
          usage = [
            { namespace = "AWS/Usage", metric_name = "CallCount", dimensions = { Service = "Bedrock AgentCore", Type = "API", Resource = "InvokeWebSearch", Class = "None" } },
            { namespace = "AWS/Usage", metric_name = "CallCount", dimensions = { Service = "Bedrock AgentCore", Type = "API", Resource = "InvokeGateway", Class = "None" } },
          ]
        }
      }
      gateways = {
        mcp = "arn:aws:bedrock-agentcore:us-east-1:123456789012:gateway/ac-demo-prod-use1-mcp-abcdefghij"
      }
      web_search = { latency_target_ms = 3000 }
      data_events = {
        trail_name  = "ac-demo-prod-use1-ai-data-events"
        bucket_name = "s3-org-log-archive-data-events-210987654321"
        kms_key_arn = "arn:aws:kms:us-east-1:210987654321:key/00000000-0000-0000-0000-000000000009"
      }
    }
    "us-west-2" = {
      name_prefix     = "ac-demo-prod-usw2-ai"
      alert_topic_arn = "arn:aws:sns:us-west-2:123456789012:ac-demo-prod-usw2-ai-alerts"
      logs_key_arn    = "arn:aws:kms:us-west-2:123456789012:key/00000000-0000-0000-0000-000000000004"
      profiles = {
        nova-pro = {
          arn                       = "arn:aws:bedrock:us-west-2:123456789012:application-inference-profile/qrst9012uvwx"
          metric_model_id           = "qrst9012uvwx"
          latency_target_ms         = 5000
          bedrock_latency_target_ms = 30000
        }
      }
    }
  }
  canary = {
    role_name = "iam-ac-demo-prod-use1-ai-canary"
  }
  role_path                = "/ai/"
  permissions_boundary_arn = "arn:aws:iam::123456789012:policy/ai/iam-ac-demo-prod-use1-ai-permissions-boundary"
  dashboard_name           = "ac-demo-prod-ai"
}

run "canary_runs_every_profile_every_five_minutes" {
  command = plan

  assert {
    condition     = toset(keys(aws_lambda_function.canary)) == toset(["us-east-1", "us-west-2"]) && aws_lambda_function.canary["us-west-2"].region == "us-west-2"
    error_message = "Each Region with profiles should have its own canary function."
  }

  assert {
    condition = alltrue([
      for function in values(aws_lambda_function.canary) :
      function.runtime == "python3.13" && function.architectures == tolist(["arm64"]) && function.handler == "index.handler" && function.timeout == 60
    ])
    error_message = "The canary should run index.handler on Python 3.13, arm64, within 60 seconds."
  }

  assert {
    condition = (
      length(aws_cloudwatch_event_rule.canary) == 3 &&
      alltrue([for rule in values(aws_cloudwatch_event_rule.canary) : rule.schedule_expression == "rate(5 minutes)"]) &&
      aws_cloudwatch_event_rule.canary["us-east-1/titan-embed"].name == "ac-demo-prod-use1-ai-canary-titan-embed"
    )
    error_message = "Each profile should have its own schedule, every 5 minutes, named after the profile."
  }

  assert {
    condition = (
      jsondecode(aws_cloudwatch_event_target.canary["us-east-1/titan-embed"].input) == {
        profile      = "titan-embed"
        profile_arn  = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/ijkl5678mnop"
        request_body = "{\"inputText\": \"ok\"}"
      } &&
      jsondecode(aws_cloudwatch_event_target.canary["us-east-1/nova-pro"].input).request_body == null
    )
    error_message = "Each schedule should pass its profile's name, ARN and request body, null for a Converse call."
  }

  assert {
    condition = alltrue([
      for target in values(aws_cloudwatch_event_target.canary) :
      target.retry_policy[0].maximum_retry_attempts == 0 && target.retry_policy[0].maximum_event_age_in_seconds == 60
    ])
    error_message = "EventBridge shouldn't redeliver a run that missed its slot."
  }

  assert {
    condition     = aws_lambda_permission.canary["us-east-1/nova-pro"].principal == "events.amazonaws.com" && aws_lambda_permission.canary["us-east-1/nova-pro"].source_arn == aws_cloudwatch_event_rule.canary["us-east-1/nova-pro"].arn
    error_message = "Only the profile's own schedule should invoke the canary."
  }

  assert {
    condition     = alltrue([for config in values(aws_lambda_function_event_invoke_config.canary) : config.maximum_retry_attempts == 0 && config.maximum_event_age_in_seconds == 60])
    error_message = "A failed run should not be retried, and a run held over a minute should be dropped."
  }

  assert {
    condition = (
      aws_cloudwatch_log_group.canary["us-east-1"].name == "/aws/lambda/ac-demo-prod-use1-ai-canary" &&
      aws_cloudwatch_log_group.canary["us-east-1"].retention_in_days == 90 &&
      aws_cloudwatch_log_group.canary["us-west-2"].kms_key_id == "arn:aws:kms:us-west-2:123456789012:key/00000000-0000-0000-0000-000000000004"
    )
    error_message = "Each canary should log to its own group, under its Region's logs key, for 90 days."
  }
}

run "canary_role_invokes_only_the_watched_profiles" {
  command = plan

  assert {
    condition     = aws_iam_role.canary.path == "/ai/" && aws_iam_role.canary.permissions_boundary == var.permissions_boundary_arn
    error_message = "The canary role should sit on the role path, under the boundary."
  }

  assert {
    condition     = jsondecode(aws_iam_role.canary.assume_role_policy).Statement[0].Principal == { Service = "lambda.amazonaws.com" }
    error_message = "Only Lambda should assume the canary role."
  }

  assert {
    condition = jsondecode(aws_iam_role.canary.assume_role_policy).Statement[0].Condition == {
      StringEquals = { "aws:SourceAccount" = "123456789012" }
      ArnLike = { "aws:SourceArn" = [
        "arn:aws:lambda:us-east-1:123456789012:function:ac-demo-prod-use1-ai-canary",
        "arn:aws:lambda:us-west-2:123456789012:function:ac-demo-prod-usw2-ai-canary",
      ] }
    }
    error_message = "Lambda should assume the canary role only for the canary functions."
  }

  assert {
    condition = (
      toset([for statement in jsondecode(aws_iam_role_policy.canary.policy).Statement : statement.Resource if statement.Sid == "InvokeTheWatchedProfiles"][0]) == toset([
        "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abcd1234efgh",
        "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/ijkl5678mnop",
        "arn:aws:bedrock:us-west-2:123456789012:application-inference-profile/qrst9012uvwx",
      ])
    )
    error_message = "The canary should invoke exactly the watched profiles."
  }

  assert {
    condition = (
      length([for statement in jsondecode(aws_iam_role_policy.canary.policy).Statement : statement if statement.Sid == "InvokeModelsThroughTheWatchedProfiles" && length(try(statement.Condition.ArnEquals["bedrock:InferenceProfileArn"], [])) == 3]) == 1 &&
      alltrue([for statement in jsondecode(aws_iam_role_policy.canary.policy).Statement : !contains(flatten([statement.Action]), "bedrock:InvokeModelWithResponseStream")])
    )
    error_message = "The models behind the profiles should be invoked only through them, and never streamed."
  }

  assert {
    condition = toset([for statement in jsondecode(aws_iam_role_policy.canary.policy).Statement : statement.Resource if statement.Sid == "RunInTheDefaultProject"][0]) == toset([
      "arn:aws:bedrock:us-east-1:123456789012:project/default",
      "arn:aws:bedrock:us-west-2:123456789012:project/default",
    ])
    error_message = "The canary should run its calls in this account's default project in each of its Regions, and no other project."
  }

  assert {
    condition     = [for statement in jsondecode(aws_iam_role_policy.canary.policy).Statement : statement.Condition.StringEquals["cloudwatch:namespace"] if statement.Sid == "RecordCanaryMetrics"][0] == "AIServices/Canary"
    error_message = "The canary should write metrics only to its namespace."
  }
}

run "canary_alarms_on_two_failures_or_two_slow_answers" {
  command = plan

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.canary_failing["us-east-1/nova-pro"].treat_missing_data == "breaching" &&
      aws_cloudwatch_metric_alarm.canary_failing["us-east-1/nova-pro"].evaluation_periods == 2 &&
      aws_cloudwatch_metric_alarm.canary_failing["us-east-1/nova-pro"].comparison_operator == "LessThanThreshold" &&
      aws_cloudwatch_metric_alarm.canary_failing["us-east-1/nova-pro"].dimensions["Profile"] == "nova-pro" &&
      startswith(aws_cloudwatch_metric_alarm.canary_failing["us-east-1/nova-pro"].alarm_description, "Critical: ")
    )
    error_message = "Two failed or missing runs in a row should raise a Critical alarm."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.canary_slow["us-east-1/titan-embed"].threshold == 2000 && startswith(aws_cloudwatch_metric_alarm.canary_slow["us-east-1/titan-embed"].alarm_description, "Warning: ")
    error_message = "Two slow answers in a row should raise a Warning at the profile's latency target."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.canary_slow["us-east-1/titan-embed"].evaluation_periods == 2 &&
      strcontains(aws_cloudwatch_metric_alarm.canary_failing["us-east-1/nova-pro"].alarm_description, "last 2 runs")
    )
    error_message = "Both canary alarms should look at the last two runs by default."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.canary_failing["us-west-2/nova-pro"].region == "us-west-2" && aws_cloudwatch_metric_alarm.canary_failing["us-west-2/nova-pro"].alarm_actions == toset(["arn:aws:sns:us-west-2:123456789012:ac-demo-prod-usw2-ai-alerts"])
    error_message = "Each alarm should sit in its Region and go to that Region's topic."
  }
}

run "bedrock_alarms_per_profile" {
  command = plan

  assert {
    condition = (
      [for query in aws_cloudwatch_metric_alarm.bedrock_server_errors["us-east-1/nova-pro"].metric_query : query.metric[0].dimensions["ModelId"] if query.id == "invocations"][0] == "abcd1234efgh" &&
      [for query in aws_cloudwatch_metric_alarm.bedrock_server_errors["us-east-1/titan-embed"].metric_query : query.metric[0].dimensions["ModelId"] if query.id == "errors"][0] == "amazon.titan-embed-text-v2:0"
    )
    error_message = "Bedrock metrics should be read under the profile's metric_model_id."
  }

  assert {
    condition = (
      toset(keys(aws_cloudwatch_metric_alarm.bedrock_server_errors)) == toset(["us-east-1", "us-west-2", "us-east-1/nova-pro", "us-east-1/titan-embed", "us-west-2/nova-pro"]) &&
      aws_cloudwatch_metric_alarm.bedrock_server_errors["us-west-2"].alarm_name == "ac-demo-prod-usw2-ai-bedrock-server-errors" &&
      aws_cloudwatch_metric_alarm.bedrock_server_errors["us-west-2"].region == "us-west-2" &&
      aws_cloudwatch_metric_alarm.bedrock_server_errors["us-west-2"].alarm_actions == toset(["arn:aws:sns:us-west-2:123456789012:ac-demo-prod-usw2-ai-alerts"]) &&
      alltrue([for query in aws_cloudwatch_metric_alarm.bedrock_server_errors["us-west-2"].metric_query : try(length(query.metric[0].dimensions), 0) == 0])
    )
    error_message = "Each Region should also alarm on the server errors of every call, read without ModelId."
  }

  assert {
    condition = alltrue([
      for alarm in values(aws_cloudwatch_metric_alarm.bedrock_server_errors) : (
        one([for query in alarm.metric_query : query.expression if query.return_data == true]) == "IF(invocations > 0, 100 * errors / invocations, 0)" &&
        { for query in alarm.metric_query : query.id => query.metric[0].metric_name if length(query.metric) > 0 } == { invocations = "Invocations", errors = "InvocationServerErrors" }
      )
    ])
    error_message = "Each server-error alarm should look at the share of calls that failed with a server error, in percent."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.bedrock_server_errors["us-east-1/nova-pro"].threshold == 5 && aws_cloudwatch_metric_alarm.bedrock_server_errors["us-east-1/nova-pro"].evaluation_periods == 3
    error_message = "The server-error rate should alarm above 5% for 3 periods by default."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.bedrock_throttles["us-east-1/nova-pro"].metric_name == "InvocationThrottles" && aws_cloudwatch_metric_alarm.bedrock_throttles["us-east-1/nova-pro"].evaluation_periods == 3
    error_message = "Throttling should alarm when it lasts 3 periods."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.bedrock_latency["us-east-1/nova-pro"].extended_statistic == "p95" && aws_cloudwatch_metric_alarm.bedrock_latency["us-east-1/nova-pro"].threshold == 5000
    error_message = "The p95 latency should warn above the profile's latency target."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.bedrock_latency["us-west-2/nova-pro"].threshold == 30000 && aws_cloudwatch_metric_alarm.canary_slow["us-west-2/nova-pro"].threshold == 5000
    error_message = "bedrock_latency_target_ms should move the p95 alarm and leave the canary's alarm at latency_target_ms."
  }
}

run "quotas_alarm_at_80_and_95_percent" {
  command = plan

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.quota["us-east-1/nova-pro-tokens/warning"].threshold == 800 &&
      aws_cloudwatch_metric_alarm.quota["us-east-1/nova-pro-tokens/critical"].threshold == 950 &&
      aws_cloudwatch_metric_alarm.quota["us-east-1/nova-pro-tokens/critical"].alarm_name == "ac-demo-prod-use1-ai-quota-nova-pro-tokens-95" &&
      startswith(aws_cloudwatch_metric_alarm.quota["us-east-1/nova-pro-tokens/warning"].alarm_description, "Warning: ")
    )
    error_message = "Each quota should warn at 80% and be critical at 95% of its value."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.quota["us-east-1/nova-pro-tokens/warning"].evaluation_periods == 3 &&
      aws_cloudwatch_metric_alarm.quota["us-east-1/nova-pro-tokens/warning"].datapoints_to_alarm == 2
    )
    error_message = "A quota alarm should need usage at its level in 2 of the last 3 minutes by default."
  }

  assert {
    condition = (
      [for query in aws_cloudwatch_metric_alarm.quota["us-east-1/nova-pro-tokens/warning"].metric_query : query.expression if query.id == "usage"][0] == "SUM([FILL(m0, 0)])" &&
      [for query in aws_cloudwatch_metric_alarm.quota["us-east-1/web-search-requests/warning"].metric_query : query.expression if query.id == "usage"][0] == "SUM([FILL(m0, 0), FILL(m1, 0)]) / 60"
    )
    error_message = "Usage should sum the quota's metrics per minute, divided by 60 for a quota per second."
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.quota) == 4
    error_message = "Only the listed quotas should be watched."
  }
}

run "alarm_periods_follow_thresholds" {
  command = plan

  variables {
    thresholds = { canary_periods = 1, quota_periods = 5, quota_datapoints_to_alarm = 4 }
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.canary_failing["us-east-1/nova-pro"].evaluation_periods == 1 &&
      aws_cloudwatch_metric_alarm.canary_slow["us-east-1/nova-pro"].evaluation_periods == 1 &&
      strcontains(aws_cloudwatch_metric_alarm.canary_failing["us-east-1/nova-pro"].alarm_description, "last run calling")
    )
    error_message = "The canary alarms should look at thresholds.canary_periods runs and name them."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.quota["us-east-1/nova-pro-tokens/critical"].evaluation_periods == 5 &&
      aws_cloudwatch_metric_alarm.quota["us-east-1/nova-pro-tokens/critical"].datapoints_to_alarm == 4
    )
    error_message = "The quota alarms should follow thresholds.quota_periods and quota_datapoints_to_alarm."
  }
}

run "agentcore_alarms" {
  command = plan

  assert {
    condition = (
      length(aws_cloudwatch_metric_alarm.web_search) == 3 &&
      one([for query in aws_cloudwatch_metric_alarm.web_search["us-east-1/errors"].metric_query : query.expression]) == "SELECT SUM(SystemErrors) FROM \"AWS/Bedrock-AgentCore\" WHERE Operation = 'InvokeWebSearch'" &&
      aws_cloudwatch_metric_alarm.web_search["us-east-1/slow"].threshold == 3000 &&
      aws_cloudwatch_metric_alarm.web_search["us-east-1/slow"].comparison_operator == "GreaterThanThreshold"
    )
    error_message = "Web Search should alarm on server errors, throttles and latency, only where it's set."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.gateway["us-east-1/mcp/errors"].dimensions["Resource"] == "arn:aws:bedrock-agentcore:us-east-1:123456789012:gateway/ac-demo-prod-use1-mcp-abcdefghij" &&
      aws_cloudwatch_metric_alarm.gateway["us-east-1/mcp/throttles"].metric_name == "Throttles" &&
      aws_cloudwatch_metric_alarm.gateway["us-east-1/mcp/rejections"].metric_name == "UserErrors" &&
      aws_cloudwatch_metric_alarm.gateway["us-east-1/mcp/rejections"].threshold == 50 &&
      aws_cloudwatch_metric_alarm.gateway["us-east-1/mcp/rejections"].evaluation_periods == 1
    )
    error_message = "Each gateway should alarm on its errors and throttles, and warn on rejections above the threshold."
  }
}

run "data_events_go_to_the_central_store" {
  command = plan

  assert {
    condition = (
      keys(aws_cloudtrail.data_events) == ["us-east-1"] &&
      aws_cloudtrail.data_events["us-east-1"].s3_bucket_name == "s3-org-log-archive-data-events-210987654321" &&
      aws_cloudtrail.data_events["us-east-1"].enable_log_file_validation &&
      !aws_cloudtrail.data_events["us-east-1"].is_multi_region_trail
    )
    error_message = "Only a Region with data_events should have a trail, to the store, with log file validation."
  }

  assert {
    condition = toset(flatten([
      for selector in aws_cloudtrail.data_events["us-east-1"].advanced_event_selector : [
        for field in selector.field_selector : field.equals if field.field == "resources.type"
      ]
    ])) == toset(["AWS::BedrockAgentCore::Gateway", "AWS::BedrockAgentCore::WebSearch"])
    error_message = "The trail should record the gateway and Web Search data events."
  }

  assert {
    condition = alltrue([
      for selector in aws_cloudtrail.data_events["us-east-1"].advanced_event_selector :
      anytrue([for field in selector.field_selector : field.field == "eventCategory" && field.equals == tolist(["Data"])])
    ])
    error_message = "The trail should record data events only."
  }
}

run "no_slack_channel_by_default" {
  command = plan

  assert {
    condition     = length(aws_chatbot_slack_channel_configuration.alerts) == 0 && length(aws_iam_role.slack) == 0
    error_message = "Without slack, nothing for Slack should be created."
  }
}

run "slack_channel_reads_alarms_only" {
  command = plan

  variables {
    slack = {
      configuration_name = "ac-demo-prod-ai-alerts"
      team_id            = "T0123ABCDE"
      channel_id         = "C0123ABCDE"
      role_name          = "iam-ac-demo-prod-use1-ai-chatbot"
      policy_name        = "iam-ac-demo-prod-use1-ai-chatbot-notifications"
    }
  }

  assert {
    condition = (
      aws_chatbot_slack_channel_configuration.alerts[0].region == "eu-west-1" &&
      aws_chatbot_slack_channel_configuration.alerts[0].user_authorization_required &&
      aws_chatbot_slack_channel_configuration.alerts[0].logging_level == "ERROR" &&
      aws_chatbot_slack_channel_configuration.alerts[0].guardrail_policy_arns == tolist([aws_iam_policy.slack[0].arn])
    )
    error_message = "The channel should run in eu-west-1, require user authorisation, log errors only, and carry the alarm-read guardrail."
  }

  assert {
    condition = toset(aws_chatbot_slack_channel_configuration.alerts[0].sns_topic_arns) == toset([
      "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts",
      "arn:aws:sns:us-west-2:123456789012:ac-demo-prod-usw2-ai-alerts",
    ])
    error_message = "The channel should take every Region's alert topic."
  }

  assert {
    condition = toset(flatten([for statement in jsondecode(aws_iam_policy.slack[0].policy).Statement : statement.Action])) == toset([
      "cloudwatch:DescribeAlarms", "cloudwatch:GetMetricData", "cloudwatch:GetMetricWidgetImage",
    ])
    error_message = "The channel's policy should allow alarm reads and charts only."
  }

  assert {
    condition     = aws_iam_role.slack[0].path == "/ai/" && aws_iam_role.slack[0].permissions_boundary == var.permissions_boundary_arn && aws_iam_policy.slack[0].path == "/ai/"
    error_message = "The channel's role and policy should sit on the role path, the role under the boundary."
  }
}

run "dashboard_shows_each_region" {
  command = plan

  assert {
    condition = (
      length([for widget in jsondecode(aws_cloudwatch_dashboard.this.dashboard_body).widgets : widget if widget.type == "text"]) == 2 &&
      length([for widget in jsondecode(aws_cloudwatch_dashboard.this.dashboard_body).widgets : widget if widget.type == "alarm"]) == 2
    )
    error_message = "The dashboard should have a heading and an alarm list for each Region."
  }

  assert {
    condition     = length([for widget in jsondecode(aws_cloudwatch_dashboard.this.dashboard_body).widgets : widget if try(startswith(widget.properties.title, "Quota "), false)]) == 2
    error_message = "The dashboard should chart each watched quota."
  }

  assert {
    condition = {
      for widget in jsondecode(aws_cloudwatch_dashboard.this.dashboard_body).widgets : widget.properties.region => {
        profiles  = [for metric in widget.properties.metrics : metric[3] if metric[1] == "InvocationClientErrors" && length(metric) == 5]
        all_calls = [for metric in widget.properties.metrics : metric[1] if length(metric) == 3]
      } if try(widget.properties.title, "") == "Amazon Bedrock: calls, errors and throttles"
      } == {
      us-east-1 = { profiles = ["abcd1234efgh", "amazon.titan-embed-text-v2:0"], all_calls = ["InvocationServerErrors", "InvocationClientErrors"] }
      us-west-2 = { profiles = ["qrst9012uvwx"], all_calls = ["InvocationServerErrors", "InvocationClientErrors"] }
    }
    error_message = "The Bedrock chart should show client errors, and the errors of every call without ModelId."
  }

  assert {
    condition = (
      length([for widget in jsondecode(aws_cloudwatch_dashboard.this.dashboard_body).widgets : widget if try(startswith(widget.properties.title, "Web Search: "), false)]) == 4 &&
      alltrue([
        for widget in jsondecode(aws_cloudwatch_dashboard.this.dashboard_body).widgets :
        length([for metric in widget.properties.metrics : metric if strcontains(try(metric[0].expression, ""), "SELECT ")]) <= 1
        if widget.type == "metric"
      ])
    )
    error_message = "Each Web Search series should have its own widget: a widget holds one Metrics Insights query."
  }

  assert {
    condition = (
      [for widget in jsondecode(aws_cloudwatch_dashboard.this.dashboard_body).widgets : widget.properties.metrics[0][0].expression if try(widget.properties.title, "") == "Quota nova-pro-tokens: usage per minute"][0] == "SUM([FILL(m0, 0)]) * 60 / PERIOD(m0)" &&
      [for widget in jsondecode(aws_cloudwatch_dashboard.this.dashboard_body).widgets : widget.properties.metrics[0][0].expression if try(widget.properties.title, "") == "Quota web-search-requests: usage per second"][0] == "SUM([FILL(m0, 0), FILL(m1, 0)]) / PERIOD(m0)"
    )
    error_message = "Each quota chart should show usage per minute or second whatever period CloudWatch draws it at."
  }
}

run "dashboard_splits_alarms_into_widgets_of_100" {
  command = plan

  variables {
    regions = {
      "us-east-1" = {
        name_prefix     = "ac-demo-prod-use1-ai"
        alert_topic_arn = "arn:aws:sns:us-east-1:123456789012:ac-demo-prod-use1-ai-alerts"
        logs_key_arn    = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000002"
        quotas = { for index in range(51) : "quota-${index}" => {
          service_code = "bedrock"
          quota_code   = "L-0000000A"
          usage        = [{ namespace = "AWS/Bedrock", metric_name = "Invocations", dimensions = { ModelId = "model-${index}" } }]
        } }
      }
    }
  }

  assert {
    condition     = [for widget in jsondecode(aws_cloudwatch_dashboard.this.dashboard_body).widgets : length(widget.properties.alarms) if widget.type == "alarm"] == [100, 2]
    error_message = "The 102 alarms of 51 quotas should fill one alarm widget of 100 and one of 2: a widget holds at most 100."
  }
}

run "critical_alarms_also_report_recovery" {
  command = plan

  assert {
    condition = alltrue([
      for alarm in [
        aws_cloudwatch_metric_alarm.canary_failing["us-east-1/nova-pro"],
        aws_cloudwatch_metric_alarm.bedrock_server_errors["us-east-1/nova-pro"],
        aws_cloudwatch_metric_alarm.bedrock_server_errors["us-east-1"],
        aws_cloudwatch_metric_alarm.bedrock_throttles["us-east-1/nova-pro"],
        aws_cloudwatch_metric_alarm.quota["us-east-1/nova-pro-tokens/critical"],
        aws_cloudwatch_metric_alarm.web_search["us-east-1/errors"],
        aws_cloudwatch_metric_alarm.web_search["us-east-1/throttles"],
        aws_cloudwatch_metric_alarm.gateway["us-east-1/mcp/errors"],
        aws_cloudwatch_metric_alarm.gateway["us-east-1/mcp/throttles"],
      ] : startswith(alarm.alarm_description, "Critical: ") && alarm.ok_actions == alarm.alarm_actions
    ])
    error_message = "Each Critical alarm should tell its topic when it's back to OK."
  }

  assert {
    condition = alltrue([
      for alarm in [
        aws_cloudwatch_metric_alarm.canary_slow["us-east-1/nova-pro"],
        aws_cloudwatch_metric_alarm.bedrock_latency["us-east-1/nova-pro"],
        aws_cloudwatch_metric_alarm.quota["us-east-1/nova-pro-tokens/warning"],
        aws_cloudwatch_metric_alarm.web_search["us-east-1/slow"],
        aws_cloudwatch_metric_alarm.gateway["us-east-1/mcp/rejections"],
      ] : startswith(alarm.alarm_description, "Warning: ") && try(length(alarm.ok_actions), 0) == 0
    ])
    error_message = "A Warning should notify only when it fires."
  }
}
