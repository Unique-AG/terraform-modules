# Model invocation logging, metadata only (model, caller, token counts), to the foundation layer's
# log group. It is one setting per Region for every Bedrock caller in the account.

resource "aws_bedrock_model_invocation_logging_configuration" "this" {
  for_each = { for region, settings in var.regions : region => settings.invocation_logging if settings.invocation_logging != null }

  region = each.key

  logging_config {
    # No data type, so records carry no request or response body. The provider has no setting
    # for audio data, which AWS includes only when it is set.
    text_data_delivery_enabled      = false
    image_data_delivery_enabled     = false
    embedding_data_delivery_enabled = false
    video_data_delivery_enabled     = false

    cloudwatch_config {
      log_group_name = each.value.log_group_name
      role_arn       = each.value.role_arn
    }
  }
}
