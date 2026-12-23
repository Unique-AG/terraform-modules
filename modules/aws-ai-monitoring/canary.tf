# The canary: a function in each source Region that each profile's schedule runs every 5
# minutes. It logs each run's outcome, never the request or the answer.

locals {
  canary_profile_arns = sort([for profile in values(local.profiles) : profile.arn])

  # Built from the names: the functions need the role first.
  canary_function_arns = [
    for region, config in var.regions :
    "arn:${local.partition}:lambda:${region}:${local.account_id}:function:${config.name_prefix}-canary"
  ]
}

resource "aws_iam_role" "canary" {
  name                 = var.canary.role_name
  description          = "AI services canary: calls each application inference profile with a fixed request"
  path                 = var.role_path
  permissions_boundary = var.permissions_boundary_arn

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "LambdaRunsTheCanary"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account_id }
        ArnLike      = { "aws:SourceArn" = local.canary_function_arns }
      }
    }]
  })
}

resource "aws_iam_role_policy" "canary" {
  name = "call-profiles-and-record"
  role = aws_iam_role.canary.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      # Only with profiles to call: an empty resource list isn't valid.
      [for statement in [
        {
          Sid      = "InvokeTheWatchedProfiles"
          Effect   = "Allow"
          Action   = "bedrock:InvokeModel"
          Resource = local.canary_profile_arns
        },
        {
          # The models behind a profile, in every Region it routes to, only through one of the
          # watched profiles. A global profile is also authorised on the model's Region-agnostic ARN.
          Sid    = "InvokeModelsThroughTheWatchedProfiles"
          Effect = "Allow"
          Action = "bedrock:InvokeModel"
          Resource = [
            "arn:${local.partition}:bedrock:*::foundation-model/*",
            "arn:${local.partition}:bedrock:::foundation-model/*",
            "arn:${local.partition}:bedrock:*:${local.account_id}:inference-profile/*",
          ]
          Condition = {
            ArnEquals = { "bedrock:InferenceProfileArn" = local.canary_profile_arns }
          }
        },
        {
          # Bedrock also authorises each call on its project: the default one, as the canary names none,
          # in any Region, as a profile can route a call elsewhere.
          Sid      = "RunInTheDefaultProject"
          Effect   = "Allow"
          Action   = "bedrock:InvokeModel"
          Resource = "arn:${local.partition}:bedrock:*:${local.account_id}:project/default"
        },
        {
          Sid    = "WriteCanaryLogs"
          Effect = "Allow"
          Action = ["logs:CreateLogStream", "logs:PutLogEvents"]
          Resource = [
            for region, config in local.canary_regions :
            "arn:${local.partition}:logs:${region}:${local.account_id}:log-group:/aws/lambda/${config.name_prefix}-canary:log-stream:*"
          ]
        },
      ] : statement if length(local.canary_profile_arns) > 0],
      [
        {
          # PutMetricData takes no resource.
          Sid      = "RecordCanaryMetrics"
          Effect   = "Allow"
          Action   = "cloudwatch:PutMetricData"
          Resource = "*"
          Condition = {
            StringEquals = { "cloudwatch:namespace" = var.canary.metric_namespace }
          }
        },
      ],
    )
  })
}

locals {
  canary_code   = file("${path.module}/canary/index.py")
  canary_config = jsonencode({ metric_namespace = var.canary.metric_namespace })
}

# Named by its content, so two instances of the module in one root never share a package.
data "archive_file" "canary" {
  type        = "zip"
  output_path = "${path.root}/.terraform/build/aws-ai-monitoring-canary-${substr(sha256("${local.canary_code}${local.canary_config}"), 0, 16)}.zip"

  source {
    content  = local.canary_code
    filename = "index.py"
  }

  source {
    content  = local.canary_config
    filename = "config.json"
  }
}

resource "aws_cloudwatch_log_group" "canary" {
  #checkov:skip=CKV_AWS_338: the canary's logs are kept as long as application logs, 90 days by default; see the README's exceptions
  for_each = local.canary_regions

  region = each.key

  name              = "/aws/lambda/${each.value.name_prefix}-canary"
  retention_in_days = var.canary.retention_in_days
  kms_key_id        = each.value.logs_key_arn

  lifecycle {
    prevent_destroy = true
  }
}

#trivy:ignore:AVD-AWS-0066
resource "aws_lambda_function" "canary" {
  #checkov:skip=CKV_AWS_50: no tracing; see the README's exceptions
  #checkov:skip=CKV_AWS_115: no reserved concurrency; see the README's exceptions
  #checkov:skip=CKV_AWS_116: no dead-letter queue; see the README's exceptions
  #checkov:skip=CKV_AWS_117: not in a VPC; see the README's exceptions
  #checkov:skip=CKV_AWS_272: no code signing; see the README's exceptions
  for_each = local.canary_regions

  region = each.key

  function_name    = "${each.value.name_prefix}-canary"
  description      = "Calls each application inference profile with a fixed request and records the outcome"
  role             = aws_iam_role.canary.arn
  runtime          = "python3.13"
  architectures    = ["arm64"]
  handler          = "index.handler"
  filename         = data.archive_file.canary.output_path
  source_code_hash = data.archive_file.canary.output_base64sha256
  memory_size      = 128
  timeout          = 60

  logging_config {
    log_format = "Text"
    log_group  = aws_cloudwatch_log_group.canary[each.key].name
  }

  depends_on = [aws_iam_role_policy.canary]
}

# A run isn't retried or kept: the next comes in 5 minutes, and a missing result is a failure.
# A run held over a minute is dropped, so it can't report in a later period.
resource "aws_lambda_function_event_invoke_config" "canary" {
  for_each = local.canary_regions

  region = each.key

  function_name                = aws_lambda_function.canary[each.key].function_name
  maximum_retry_attempts       = 0
  maximum_event_age_in_seconds = 60
}

resource "aws_cloudwatch_event_rule" "canary" {
  for_each = local.profiles

  region = each.value.region

  name                = "${each.value.name_prefix}-canary-${each.value.name}"
  description         = "Runs the canary for ${each.value.name} every 5 minutes"
  schedule_expression = "rate(5 minutes)"
}

resource "aws_cloudwatch_event_target" "canary" {
  for_each = local.profiles

  region = each.value.region

  rule      = aws_cloudwatch_event_rule.canary[each.key].name
  target_id = "canary"
  arn       = aws_lambda_function.canary[each.value.region].arn

  input = jsonencode({
    profile      = each.value.name
    profile_arn  = each.value.arn
    request_body = each.value.request_body
  })

  retry_policy {
    maximum_retry_attempts       = 0
    maximum_event_age_in_seconds = 60
  }
}

resource "aws_lambda_permission" "canary" {
  for_each = local.profiles

  region = each.value.region

  statement_id  = "Schedule-${each.value.name}"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.canary[each.value.region].function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.canary[each.key].arn
}
