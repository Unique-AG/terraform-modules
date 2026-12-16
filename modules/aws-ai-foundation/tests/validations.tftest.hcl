mock_provider "aws" {}

variables {
  names = {
    data_key_alias          = "kms-ac-demo-prod-use1-ai-data"
    logs_key_alias          = "kms-ac-demo-prod-use1-ai-logs"
    alerts_key_alias        = "kms-ac-demo-prod-use1-ai-alerts"
    alerts_topic            = "ac-demo-prod-use1-ai-alerts"
    invocation_log_group    = "/ac-demo-prod-use1/bedrock/model-invocations"
    invocation_logging_role = "iam-ac-demo-prod-use1-ai-invocation-logging"
  }
  permissions_boundary_arn = null
}

run "region_rejects_a_name" {
  command = plan

  variables {
    region = "virginia"
  }

  expect_failures = [var.region]
}

run "alias_rejects_the_alias_prefix" {
  command = plan

  variables {
    names = {
      data_key_alias          = "alias/kms-ac-demo-prod-use1-ai-data"
      logs_key_alias          = "kms-ac-demo-prod-use1-ai-logs"
      alerts_key_alias        = "kms-ac-demo-prod-use1-ai-alerts"
      alerts_topic            = "ac-demo-prod-use1-ai-alerts"
      invocation_log_group    = "/ac-demo-prod-use1/bedrock/model-invocations"
      invocation_logging_role = "iam-ac-demo-prod-use1-ai-invocation-logging"
    }
  }

  expect_failures = [var.names]
}

run "alias_rejects_the_aws_prefix" {
  command = plan

  variables {
    names = {
      data_key_alias          = "kms-ac-demo-prod-use1-ai-data"
      logs_key_alias          = "aws/logs"
      alerts_key_alias        = "kms-ac-demo-prod-use1-ai-alerts"
      alerts_topic            = "ac-demo-prod-use1-ai-alerts"
      invocation_log_group    = "/ac-demo-prod-use1/bedrock/model-invocations"
      invocation_logging_role = "iam-ac-demo-prod-use1-ai-invocation-logging"
    }
  }

  expect_failures = [var.names]
}

run "alias_rejects_a_space" {
  command = plan

  variables {
    names = {
      data_key_alias          = "kms-ac-demo-prod-use1-ai-data"
      logs_key_alias          = "kms-ac-demo-prod-use1-ai-logs"
      alerts_key_alias        = "kms ai alerts"
      alerts_topic            = "ac-demo-prod-use1-ai-alerts"
      invocation_log_group    = "/ac-demo-prod-use1/bedrock/model-invocations"
      invocation_logging_role = "iam-ac-demo-prod-use1-ai-invocation-logging"
    }
  }

  expect_failures = [var.names]
}

run "aliases_must_differ" {
  command = plan

  variables {
    names = {
      data_key_alias          = "kms-ac-demo-prod-use1-ai-data"
      logs_key_alias          = "kms-ac-demo-prod-use1-ai-data"
      alerts_key_alias        = "kms-ac-demo-prod-use1-ai-alerts"
      alerts_topic            = "ac-demo-prod-use1-ai-alerts"
      invocation_log_group    = "/ac-demo-prod-use1/bedrock/model-invocations"
      invocation_logging_role = "iam-ac-demo-prod-use1-ai-invocation-logging"
    }
  }

  expect_failures = [var.names]
}

run "topic_rejects_a_dot" {
  command = plan

  variables {
    names = {
      data_key_alias          = "kms-ac-demo-prod-use1-ai-data"
      logs_key_alias          = "kms-ac-demo-prod-use1-ai-logs"
      alerts_key_alias        = "kms-ac-demo-prod-use1-ai-alerts"
      alerts_topic            = "ac.demo.alerts"
      invocation_log_group    = "/ac-demo-prod-use1/bedrock/model-invocations"
      invocation_logging_role = "iam-ac-demo-prod-use1-ai-invocation-logging"
    }
  }

  expect_failures = [var.names]
}

run "deletion_window_rejects_fewer_than_7_days" {
  command = plan

  variables {
    key_deletion_window_in_days = 6
  }

  expect_failures = [var.key_deletion_window_in_days]
}

run "deletion_window_rejects_more_than_30_days" {
  command = plan

  variables {
    key_deletion_window_in_days = 31
  }

  expect_failures = [var.key_deletion_window_in_days]
}

run "deletion_window_rejects_a_fraction" {
  command = plan

  variables {
    key_deletion_window_in_days = 10.5
  }

  expect_failures = [var.key_deletion_window_in_days]
}

run "invocation_log_group_rejects_the_aws_prefix" {
  command = plan

  variables {
    names = {
      data_key_alias          = "kms-ac-demo-prod-use1-ai-data"
      logs_key_alias          = "kms-ac-demo-prod-use1-ai-logs"
      alerts_key_alias        = "kms-ac-demo-prod-use1-ai-alerts"
      alerts_topic            = "ac-demo-prod-use1-ai-alerts"
      invocation_log_group    = "aws/bedrock"
      invocation_logging_role = "iam-ac-demo-prod-use1-ai-invocation-logging"
    }
  }

  expect_failures = [var.names]
}

run "invocation_logging_role_rejects_a_slash" {
  command = plan

  variables {
    names = {
      data_key_alias          = "kms-ac-demo-prod-use1-ai-data"
      logs_key_alias          = "kms-ac-demo-prod-use1-ai-logs"
      alerts_key_alias        = "kms-ac-demo-prod-use1-ai-alerts"
      alerts_topic            = "ac-demo-prod-use1-ai-alerts"
      invocation_log_group    = "/ac-demo-prod-use1/bedrock/model-invocations"
      invocation_logging_role = "ai/iam-ac-demo-prod-use1-ai-invocation-logging"
    }
  }

  expect_failures = [var.names]
}

run "retention_rejects_a_period_cloudwatch_lacks" {
  command = plan

  variables {
    invocation_log_retention_in_days = 100
  }

  expect_failures = [var.invocation_log_retention_in_days]
}

run "role_path_rejects_a_missing_trailing_slash" {
  command = plan

  variables {
    role_path = "/ai"
  }

  expect_failures = [var.role_path]
}

run "boundary_rejects_a_role_arn" {
  command = plan

  variables {
    permissions_boundary_arn = "arn:aws:iam::123456789012:role/ai/boundary"
  }

  expect_failures = [var.permissions_boundary_arn]
}

run "boundary_accepts_an_aws_managed_policy" {
  command = plan

  variables {
    permissions_boundary_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
  }
}

run "role_path_accepts_printable_ascii" {
  command = plan

  variables {
    role_path = "/ai~team+ops/eu/"
  }
}
