# The Slack channel for every Region's alert topic, through Amazon Q Developer in chat
# applications, once a person has authorised the Slack workspace in the account. Its role and
# guardrail are one policy: alarm reads and charts only. Without a guardrail, channel members
# would get the service's default of administrator access.

resource "aws_iam_policy" "slack" {
  count = local.slack ? 1 : 0

  name        = var.slack.policy_name
  description = "Alarm reads and charts only: the Slack channel's role and guardrail"
  path        = var.role_path

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadAlarms"
        Effect   = "Allow"
        Action   = "cloudwatch:DescribeAlarms"
        Resource = "arn:${local.partition}:cloudwatch:*:${local.account_id}:alarm:*"
      },
      {
        # Neither action takes a resource.
        Sid      = "ReadAlarmCharts"
        Effect   = "Allow"
        Action   = ["cloudwatch:GetMetricData", "cloudwatch:GetMetricWidgetImage"]
        Resource = "*"
      },
    ]
  })
}

resource "aws_iam_role" "slack" {
  count = local.slack ? 1 : 0

  name                 = var.slack.role_name
  description          = "The AI services Slack channel: alarm reads and charts"
  path                 = var.role_path
  permissions_boundary = var.permissions_boundary_arn

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "ChatApplicationsService"
      Effect    = "Allow"
      Principal = { Service = "chatbot.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "slack" {
  count = local.slack ? 1 : 0

  role       = aws_iam_role.slack[0].name
  policy_arn = aws_iam_policy.slack[0].arn
}

resource "aws_chatbot_slack_channel_configuration" "alerts" {
  count = local.slack ? 1 : 0

  region = var.slack.region

  configuration_name = var.slack.configuration_name
  slack_team_id      = var.slack.team_id
  slack_channel_id   = var.slack.channel_id
  iam_role_arn       = aws_iam_role.slack[0].arn

  guardrail_policy_arns       = [aws_iam_policy.slack[0].arn]
  user_authorization_required = true
  logging_level               = "ERROR"

  sns_topic_arns = local.alert_topic_arns

  depends_on = [aws_iam_role_policy_attachment.slack]
}
