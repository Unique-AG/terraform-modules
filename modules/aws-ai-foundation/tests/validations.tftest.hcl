mock_provider "aws" {}

variables {
  names = {
    data_key_alias   = "kms-ac-demo-prod-use1-ai-data"
    logs_key_alias   = "kms-ac-demo-prod-use1-ai-logs"
    alerts_key_alias = "kms-ac-demo-prod-use1-ai-alerts"
    alerts_topic     = "ac-demo-prod-use1-ai-alerts"
  }
  alert_publishers = ["cloudwatch"]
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
      data_key_alias   = "alias/kms-ac-demo-prod-use1-ai-data"
      logs_key_alias   = "kms-ac-demo-prod-use1-ai-logs"
      alerts_key_alias = "kms-ac-demo-prod-use1-ai-alerts"
      alerts_topic     = "ac-demo-prod-use1-ai-alerts"
    }
  }

  expect_failures = [var.names]
}

run "alias_rejects_the_aws_prefix" {
  command = plan

  variables {
    names = {
      data_key_alias   = "kms-ac-demo-prod-use1-ai-data"
      logs_key_alias   = "aws/logs"
      alerts_key_alias = "kms-ac-demo-prod-use1-ai-alerts"
      alerts_topic     = "ac-demo-prod-use1-ai-alerts"
    }
  }

  expect_failures = [var.names]
}

run "alias_rejects_a_space" {
  command = plan

  variables {
    names = {
      data_key_alias   = "kms-ac-demo-prod-use1-ai-data"
      logs_key_alias   = "kms-ac-demo-prod-use1-ai-logs"
      alerts_key_alias = "kms ai alerts"
      alerts_topic     = "ac-demo-prod-use1-ai-alerts"
    }
  }

  expect_failures = [var.names]
}

run "aliases_must_differ" {
  command = plan

  variables {
    names = {
      data_key_alias   = "kms-ac-demo-prod-use1-ai-data"
      logs_key_alias   = "kms-ac-demo-prod-use1-ai-data"
      alerts_key_alias = "kms-ac-demo-prod-use1-ai-alerts"
      alerts_topic     = "ac-demo-prod-use1-ai-alerts"
    }
  }

  expect_failures = [var.names]
}

run "topic_rejects_a_dot" {
  command = plan

  variables {
    names = {
      data_key_alias   = "kms-ac-demo-prod-use1-ai-data"
      logs_key_alias   = "kms-ac-demo-prod-use1-ai-logs"
      alerts_key_alias = "kms-ac-demo-prod-use1-ai-alerts"
      alerts_topic     = "ac.demo.alerts"
    }
  }

  expect_failures = [var.names]
}

run "publishers_reject_an_unknown_service" {
  command = plan

  variables {
    alert_publishers = ["events"]
  }

  expect_failures = [var.alert_publishers]
}

run "publishers_reject_none" {
  command = plan

  variables {
    alert_publishers = []
  }

  expect_failures = [var.alert_publishers]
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
