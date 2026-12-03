# The account's monthly cost budget. Every account is told at 80% and 100% of
# actual and forecast spend. A hard spend limit also stops model and search calls at 100%
# of actual spend: an AWS Budgets action attaches a Deny policy to the named roles, and
# AWS detaches it at the start of the next budget period. The canary's role is never
# named, so monitoring keeps running.
#
# The stopped roles keep their own permissions in inline policies, and nothing manages
# their attached policies exclusively, so an apply doesn't remove the Deny.

locals {
  hard_limit = var.budget.spend_limit == "hard"

  budget_notifications = {
    actual-80      = { type = "ACTUAL", threshold = 80 }
    actual-100     = { type = "ACTUAL", threshold = 100 }
    forecasted-80  = { type = "FORECASTED", threshold = 80 }
    forecasted-100 = { type = "FORECASTED", threshold = 100 }
  }

  stop_role_names = [for arn in var.budget.stop_role_arns : element(split("/", arn), length(split("/", arn)) - 1)]

  # A Deny on every resource: it must stop calls whatever profile, model or tool they name.
  stopped_actions = [
    "bedrock:InvokeModel",
    "bedrock:InvokeModelWithResponseStream",
    "bedrock-agentcore:InvokeWebSearch",
  ]
}

resource "aws_budgets_budget" "account" {
  name         = var.budget.name
  budget_type  = "COST"
  limit_amount = tostring(var.budget.monthly_limit)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  dynamic "notification" {
    for_each = local.budget_notifications

    content {
      comparison_operator        = "GREATER_THAN"
      notification_type          = notification.value.type
      threshold                  = notification.value.threshold
      threshold_type             = "PERCENTAGE"
      subscriber_sns_topic_arns  = [var.budget.alert_topic_arn]
      subscriber_email_addresses = var.budget.contacts
    }
  }
}

resource "aws_iam_policy" "budget_stop" {
  count = local.hard_limit ? 1 : 0

  name        = var.budget.stop_policy_name
  description = "Attached by the account's budget at 100% of actual spend: stops model and search calls"
  path        = var.role_path

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "StopModelAndSearchCalls"
      Effect   = "Deny"
      Action   = local.stopped_actions
      Resource = "*"
    }]
  })
}

resource "aws_iam_role" "budget_stop" {
  count = local.hard_limit ? 1 : 0

  name                 = var.budget.stop_role_name
  description          = "AWS Budgets attaches and detaches the spend-limit Deny on the account's model and search roles"
  path                 = var.role_path
  permissions_boundary = var.permissions_boundary_arn

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "BudgetsInThisAccount"
      Effect    = "Allow"
      Principal = { Service = "budgets.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account_id }
        ArnLike      = { "aws:SourceArn" = "arn:${local.partition}:budgets::${local.account_id}:*" }
      }
    }]
  })
}

# Only the Deny policy, only on the named roles.
resource "aws_iam_role_policy" "budget_stop" {
  count = local.hard_limit ? 1 : 0

  name = "attach-spend-limit-deny"
  role = aws_iam_role.budget_stop[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "AttachOnlyTheSpendLimitDeny"
      Effect   = "Allow"
      Action   = ["iam:AttachRolePolicy", "iam:DetachRolePolicy"]
      Resource = var.budget.stop_role_arns
      Condition = {
        ArnEquals = { "iam:PolicyARN" = aws_iam_policy.budget_stop[0].arn }
      }
    }]
  })
}

resource "aws_budgets_budget_action" "stop" {
  count = local.hard_limit ? 1 : 0

  budget_name        = aws_budgets_budget.account.name
  action_type        = "APPLY_IAM_POLICY"
  approval_model     = "AUTOMATIC"
  notification_type  = "ACTUAL"
  execution_role_arn = aws_iam_role.budget_stop[0].arn

  action_threshold {
    action_threshold_type  = "PERCENTAGE"
    action_threshold_value = 100
  }

  definition {
    iam_action_definition {
      policy_arn = aws_iam_policy.budget_stop[0].arn
      roles      = local.stop_role_names
    }
  }

  # The client loses service when the action runs, so it alerts the platform team and the
  # client's owner.
  subscriber {
    subscription_type = "SNS"
    address           = var.budget.alert_topic_arn
  }

  dynamic "subscriber" {
    for_each = toset(var.budget.contacts)

    content {
      subscription_type = "EMAIL"
      address           = subscriber.value
    }
  }

  lifecycle {
    precondition {
      condition     = alltrue([for arn in var.budget.stop_role_arns : split(":", arn)[4] == local.account_id])
      error_message = "budget.stop_role_arns must be roles in this account."
    }
  }

  depends_on = [aws_iam_role_policy.budget_stop]
}
