# AgentCore data events, the calls to the MCP gateways and Web Search, to the central store in
# the same Region, for an account whose organisation trail records management events.

#trivy:ignore:AVD-AWS-0014
#trivy:ignore:AVD-AWS-0162
resource "aws_cloudtrail" "data_events" {
  #checkov:skip=CKV_AWS_67: one trail per source Region, for its data events only; see the README's exceptions
  #checkov:skip=CKV_AWS_252: no delivery notifications; see the README's exceptions
  #checkov:skip=CKV2_AWS_10: no copy in CloudWatch Logs; see the README's exceptions
  for_each = local.data_event_regions

  region = each.key

  name                          = each.value.trail_name
  s3_bucket_name                = each.value.bucket_name
  kms_key_id                    = each.value.kms_key_arn
  is_multi_region_trail         = false
  include_global_service_events = false
  enable_log_file_validation    = true

  advanced_event_selector {
    name = "MCP gateway calls"

    field_selector {
      field  = "eventCategory"
      equals = ["Data"]
    }

    field_selector {
      field  = "resources.type"
      equals = ["AWS::BedrockAgentCore::Gateway"]
    }
  }

  advanced_event_selector {
    name = "Web Search calls"

    field_selector {
      field  = "eventCategory"
      equals = ["Data"]
    }

    field_selector {
      field  = "resources.type"
      equals = ["AWS::BedrockAgentCore::WebSearch"]
    }
  }
}
