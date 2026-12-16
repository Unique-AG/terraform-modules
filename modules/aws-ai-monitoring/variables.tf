variable "regions" {
  description = <<-EOT
    What to watch in each source Region, keyed by Region. Every short name, and name_prefix, is lowercase letters and
    digits in groups joined by single hyphens.
    - name_prefix, at most 50 characters, starts the names of the Region's canary, schedules and alarms.
    - alert_topic_arn and logs_key_arn are the foundation's topic and logs key in that Region.
    - profiles are the ai layer's application inference profiles, keyed by a short name that keeps
      name_prefix-canary-name within 64 characters. Each gets a canary every 5 minutes and Bedrock alarms.
      metric_model_id is the ModelId under which Amazon Bedrock publishes the profile's metrics: the profile's ID.
      request_body, if set, is the InvokeModel body, as JSON, the canary sends, for a model without Converse such as an
      embedding model; otherwise the canary sends a fixed prompt through Converse.
      latency_target_ms, a whole number of at least 1, is the latency above which the canary's alarm warns; a call
      without an answer for 30 seconds fails instead. The canary asks for a short answer, so bedrock_latency_target_ms
      can set a higher one for the Bedrock latency alarm, which covers every call to the profile (default:
      latency_target_ms).
    - quotas are watched at 80% (Warning) and 95% (Critical) of their current value: the service and quota code, the
      unit the quota counts per (minute or second), and the metrics whose sum per minute is its usage: one to ten, as
      an alarm sums at most ten.
    - gateways are the MCP gateways' ARNs, keyed by a short name.
    - web_search turns on the alarms on Web Search calls, with the latency, a whole number of at least 1, above which
      they warn.
    - data_events, if set, is the trail of the Region's AgentCore data events to the central store in that Region: the
      trail's name, the store's bucket and the store key's ARN, not an alias.
  EOT
  type = map(object({
    name_prefix     = string
    alert_topic_arn = string
    logs_key_arn    = string
    profiles = optional(map(object({
      arn                       = string
      metric_model_id           = string
      request_body              = optional(string)
      latency_target_ms         = number
      bedrock_latency_target_ms = optional(number)
    })), {})
    quotas = optional(map(object({
      service_code = string
      quota_code   = string
      per          = optional(string, "minute")
      usage = list(object({
        namespace   = string
        metric_name = string
        dimensions  = map(string)
      }))
    })), {})
    gateways = optional(map(string), {})
    web_search = optional(object({
      latency_target_ms = number
    }))
    data_events = optional(object({
      trail_name  = string
      bucket_name = string
      kms_key_arn = string
    }))
  }))
  nullable = false

  validation {
    condition     = length(var.regions) > 0 && alltrue([for region in keys(var.regions) : can(regex("^[a-z]{2,4}(-[a-z]+)+-[0-9]+$", region))])
    error_message = "regions must name at least one Region, keyed by its code, such as us-east-1."
  }

  validation {
    condition     = alltrue([for config in values(var.regions) : can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", config.name_prefix)) && length(config.name_prefix) <= 50])
    error_message = "Each name_prefix must be at most 50 lowercase letters or digits, in groups joined by single hyphens."
  }

  validation {
    condition = alltrue([
      for region, config in var.regions :
      can(regex("^arn:aws[a-z-]*:sns:${region}:[0-9]{12}:[A-Za-z0-9_-]{1,256}$", config.alert_topic_arn)) &&
      can(regex("^arn:aws[a-z-]*:kms:${region}:[0-9]{12}:key/(mrk-[a-f0-9]{32}|[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12})$", config.logs_key_arn))
    ])
    error_message = "Each Region's alert_topic_arn must be an SNS topic ARN and its logs_key_arn a KMS key ARN (not an alias), both in that Region."
  }

  validation {
    condition = alltrue(flatten([
      for region, config in var.regions : [
        for name, profile in config.profiles :
        can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", name)) && length("${config.name_prefix}-canary-${name}") <= 64 &&
        can(regex("^arn:aws[a-z-]*:bedrock:${region}:[0-9]{12}:application-inference-profile/[a-zA-Z0-9:.-]+$", profile.arn))
      ]
    ]))
    error_message = "Each profile needs a short lowercase name that keeps name_prefix-canary-name within 64 characters, and the ARN of an application inference profile in its Region."
  }

  validation {
    condition = alltrue(flatten([
      for config in values(var.regions) : [
        for profile in values(config.profiles) :
        can(regex("^[a-zA-Z0-9:./_-]+$", profile.metric_model_id)) &&
        (profile.request_body == null || can(jsondecode(profile.request_body))) &&
        alltrue([
          for target in [profile.latency_target_ms, coalesce(profile.bedrock_latency_target_ms, profile.latency_target_ms)] :
          target >= 1 && floor(target) == target
        ])
      ]
    ]))
    error_message = "Each profile needs a metric_model_id, the profile's ID; its request_body must be JSON if set, and its latency_target_ms and bedrock_latency_target_ms whole numbers of at least 1."
  }

  validation {
    condition = alltrue(flatten([
      for config in values(var.regions) : [
        for name, quota in config.quotas :
        can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", name)) && can(regex("^[a-zA-Z][a-zA-Z0-9-]{1,62}$", quota.service_code)) &&
        can(regex("^[a-zA-Z][a-zA-Z0-9-]{1,127}$", quota.quota_code)) && contains(["minute", "second"], quota.per) && length(quota.usage) > 0 &&
        length(quota.usage) <= 10
      ]
    ]))
    error_message = "Each quota needs a short lowercase name, a service code, a quota code such as L-1234ABCD, per minute or second, and one to ten usage metrics."
  }

  validation {
    condition = alltrue(flatten([
      for region, config in var.regions : [
        for name, arn in config.gateways :
        can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", name)) && can(regex("^arn:aws[a-z-]*:bedrock-agentcore:${region}:[0-9]{12}:gateway/[0-9a-z-]+$", arn))
      ]
    ]))
    error_message = "Each gateway needs a short lowercase name and the ARN of an AgentCore gateway in its Region."
  }

  validation {
    condition = alltrue([
      for config in values(var.regions) :
      config.web_search == null || try(config.web_search.latency_target_ms >= 1 && floor(config.web_search.latency_target_ms) == config.web_search.latency_target_ms, false)
    ])
    error_message = "Each web_search latency_target_ms must be a whole number of at least 1."
  }

  validation {
    condition = alltrue([
      for region, config in var.regions :
      config.data_events == null || try(
        can(regex("^[A-Za-z0-9]+([._-][A-Za-z0-9]+)*$", config.data_events.trail_name)) &&
        length(config.data_events.trail_name) >= 3 && length(config.data_events.trail_name) <= 128 &&
        !can(regex("^[0-9]{1,3}([.][0-9]{1,3}){3}$", config.data_events.trail_name)) &&
        can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", config.data_events.bucket_name)) &&
        !can(regex("[.][.]|^[0-9]{1,3}([.][0-9]{1,3}){3}$", config.data_events.bucket_name)) &&
        can(regex("^arn:aws[a-z-]*:kms:${region}:[0-9]{12}:key/(mrk-[a-f0-9]{32}|[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12})$", config.data_events.kms_key_arn)),
        false
      )
    ])
    error_message = "Each data_events needs a trail name, the store's bucket name, and the store key's ARN (not an alias) in that Region."
  }
}

variable "canary" {
  description = <<-EOT
    The canary's role, the second named invoker of the account's models; the CloudWatch namespace its metrics go
    to; and how long its log groups keep the outcome of each run (90 days, the period for application logs, by default).
  EOT
  type = object({
    role_name         = string
    metric_namespace  = optional(string, "AIServices/Canary")
    retention_in_days = optional(number, 90)
  })
  nullable = false

  validation {
    condition     = can(regex("^[A-Za-z0-9+=,.@_-]{1,64}$", var.canary.role_name))
    error_message = "canary.role_name must be 1 to 64 letters, digits or + = , . @ _ -."
  }

  validation {
    condition     = can(regex("^[A-Za-z0-9._/# -][A-Za-z0-9._/#: -]{0,254}$", var.canary.metric_namespace)) && can(regex("[^ ]", var.canary.metric_namespace)) && !startswith(var.canary.metric_namespace, "AWS/")
    error_message = "canary.metric_namespace must be a custom CloudWatch namespace: not only spaces, not starting with a colon or AWS/."
  }

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.canary.retention_in_days)
    error_message = "canary.retention_in_days must be a period CloudWatch Logs offers, such as 90."
  }
}

variable "thresholds" {
  description = <<-EOT
    Alarm thresholds, besides each profile's latency targets and the quotas' fixed 80% and 95%: the Bedrock server-error
    rate in percent (Critical); how many 5-minute periods in a row, leaving out periods without data, an error or
    throttling must last to count as sustained; how many canary runs in a row must fail or answer slowly; how many
    1-minute periods a quota alarm looks at, and in how many of them usage must reach the level; the AgentCore server
    errors or throttles per 5 minutes that count (Critical); and the requests per 5 minutes a gateway may reject, at its
    authorizer or as invalid, before it warns. Each number of periods is a whole number from 1 to 12,
    quota_datapoints_to_alarm is at most quota_periods, and the two AgentCore counts are at least 1.
  EOT
  type = object({
    bedrock_server_error_percent = optional(number, 5)
    sustained_periods            = optional(number, 3)
    canary_periods               = optional(number, 2)
    quota_periods                = optional(number, 3)
    quota_datapoints_to_alarm    = optional(number, 2)
    agentcore_errors             = optional(number, 1)
    gateway_rejections           = optional(number, 50)
  })
  default  = {}
  nullable = false

  validation {
    condition = (
      var.thresholds.bedrock_server_error_percent > 0 && var.thresholds.bedrock_server_error_percent <= 100 &&
      alltrue([for periods in [var.thresholds.sustained_periods, var.thresholds.canary_periods, var.thresholds.quota_periods] : periods >= 1 && periods <= 12 && floor(periods) == periods]) &&
      var.thresholds.quota_datapoints_to_alarm >= 1 && var.thresholds.quota_datapoints_to_alarm <= var.thresholds.quota_periods &&
      floor(var.thresholds.quota_datapoints_to_alarm) == var.thresholds.quota_datapoints_to_alarm &&
      var.thresholds.agentcore_errors >= 1 && var.thresholds.gateway_rejections >= 1
    )
    error_message = "thresholds: the error percent must be above 0 and at most 100; sustained_periods, canary_periods and quota_periods whole numbers from 1 to 12; quota_datapoints_to_alarm a whole number from 1 to quota_periods; and the counts at least 1."
  }
}

variable "role_path" {
  description = "IAM path for the roles and the policy this module creates. An account may put its AI roles and policies under their own path."
  type        = string
  default     = "/"
  nullable    = false

  validation {
    condition     = length(var.role_path) <= 512 && can(regex("^(/|/[\\x21-\\x7F]+/)$", var.role_path))
    error_message = "role_path must be / or start and end with a slash, such as /ai/, with printable ASCII between, and hold at most 512 characters."
  }
}

variable "permissions_boundary_arn" {
  description = "Permissions boundary for the roles, or null for none. The account's apply role may require one on every role it writes."
  type        = string
  nullable    = true

  validation {
    condition     = var.permissions_boundary_arn == null || can(regex("^arn:aws[a-z-]*:iam::([0-9]{12}|aws):policy/.+$", var.permissions_boundary_arn))
    error_message = "permissions_boundary_arn must be an IAM policy ARN or null."
  }
}

variable "dashboard_name" {
  description = "Name of the account's CloudWatch dashboard, which the operators read through their read-only access."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_-]{1,255}$", var.dashboard_name))
    error_message = "dashboard_name must be 1 to 255 letters, digits, underscores or hyphens."
  }
}

variable "slack" {
  description = <<-EOT
    The Slack channel the alert topics post to, through Amazon Q Developer in chat applications, or null for none until
    a person has authorised the Slack workspace in the account. Names the configuration, its role, and the policy that is
    both the role's permissions and the channel's guardrail (alarm reads and charts only). region is where the
    configuration's control plane runs, one of us-east-2, us-west-2, ap-southeast-1 and eu-west-1; it takes topics
    from every Region.
  EOT
  type = object({
    configuration_name = string
    team_id            = string
    channel_id         = string
    role_name          = string
    policy_name        = string
    region             = optional(string, "eu-west-1")
  })
  default = null

  validation {
    condition = var.slack == null || try(
      can(regex("^[A-Za-z0-9_-]{1,128}$", var.slack.configuration_name)) &&
      can(regex("^[A-Z0-9]{1,255}$", var.slack.team_id)) &&
      can(regex("^[A-Za-z0-9]{1,255}$", var.slack.channel_id)) &&
      can(regex("^[A-Za-z0-9+=,.@_-]{1,64}$", var.slack.role_name)) &&
      can(regex("^[A-Za-z0-9+=,.@_-]{1,128}$", var.slack.policy_name)),
      false
    )
    error_message = "slack needs a configuration name, a workspace ID such as T0123ABCD, a channel ID such as C0123ABCD (not the channel's name), and role and policy names."
  }

  validation {
    condition     = var.slack == null || try(lower(var.slack.role_name) != lower(var.canary.role_name), false)
    error_message = "slack.role_name must differ from canary.role_name; IAM ignores case in role names."
  }

  validation {
    condition     = var.slack == null || try(contains(["us-east-2", "us-west-2", "ap-southeast-1", "eu-west-1"], var.slack.region), false)
    error_message = "slack.region must be one where its control plane runs: us-east-2, us-west-2, ap-southeast-1 or eu-west-1."
  }
}
