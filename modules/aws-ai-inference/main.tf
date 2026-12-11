# Application inference profiles and quota increases in each source Region.

data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition

  profiles = merge([
    for region, settings in var.regions : {
      for name, profile in settings.profiles : "${region}/${name}" => {
        region = region
        name   = name
        # A system-defined inference profile's ARN holds the account; a foundation model's doesn't.
        copy_from = profile.system_profile_id != null ? (
          "arn:${local.partition}:bedrock:${region}:${local.account_id}:inference-profile/${profile.system_profile_id}"
          ) : (
          "arn:${local.partition}:bedrock:${region}::foundation-model/${profile.model_id}"
        )
        source_id = coalesce(profile.system_profile_id, profile.model_id)
      }
    }
  ]...)

  quota_requests = merge([
    for region, settings in var.regions : {
      for label, request in settings.quota_requests : "${region}/${label}" => merge(request, {
        region = region
        # Rounded to six decimals before ceil: a factor binary can't hold exactly, such as
        # 1.2, would otherwise round 100 x 1.2 up to 121.
        value = ceil(tonumber(format("%.6f", request.expected_peak * var.quota_headroom)))
      })
    }
  ]...)
}

resource "aws_bedrock_inference_profile" "this" {
  for_each = local.profiles

  region = each.value.region

  name = each.value.name
  # Bedrock allows only letters, digits, colons, dots and single separators here.
  description = "Application profile copying ${each.value.source_id}"

  model_source {
    copy_from = each.value.copy_from
  }
}

data "aws_servicequotas_service_quota" "current" {
  for_each = local.quota_requests

  region = each.value.region

  service_code = each.value.service_code
  quota_code   = each.value.quota_code
}

# A request above the current value opens a quota increase case; AWS may grant less. A quota
# already at or above the request keeps its value, since the provider can't ask for less.
resource "aws_servicequotas_service_quota" "this" {
  for_each = local.quota_requests

  region = each.value.region

  service_code = each.value.service_code
  quota_code   = each.value.quota_code
  value        = max(each.value.value, data.aws_servicequotas_service_quota.current[each.key].value)
}
