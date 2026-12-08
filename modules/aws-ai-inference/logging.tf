# Model invocation logging in each source Region: records to a log group under the logs key,
# bodies over 100 KB and image and video data to the Region's bucket under the data key.

locals {
  # Bedrock writes large bodies under this prefix, then AWSLogs/<account>/BedrockModelInvocationLogs/.
  large_body_prefix = "invocation-bodies"

  # AWS fixes the log stream Bedrock writes to.
  invocation_log_stream = "aws/bedrock/modelinvocations"

  bedrock_source_arns = [for region in keys(var.regions) : "arn:${local.partition}:bedrock:${region}:${local.account_id}:*"]
}

resource "aws_cloudwatch_log_group" "invocations" {
  #checkov:skip=CKV_AWS_338: invocation logs are kept 90 days, not a year; see the README's exceptions
  for_each = var.regions

  region = each.key

  name              = each.value.invocation_log_group_name
  retention_in_days = var.invocation_log_retention_in_days
  kms_key_id        = each.value.logs_key_arn

  lifecycle {
    prevent_destroy = true
  }
}

#trivy:ignore:AVD-AWS-0089
resource "aws_s3_bucket" "invocation_bodies" {
  #checkov:skip=CKV_AWS_18: no server access logs; see the README's exceptions
  #checkov:skip=CKV_AWS_144: invocation content stays in its Region; see the README's exceptions
  #checkov:skip=CKV2_AWS_62: nothing processes a delivery as it lands; see the README's exceptions
  for_each = var.regions

  region = each.key

  bucket = each.value.invocation_log_bucket_name

  lifecycle {
    prevent_destroy = true
  }
}

# Bedrock needs ACLs disabled for the bucket policy to take effect.
resource "aws_s3_bucket_ownership_controls" "invocation_bodies" {
  for_each = var.regions

  region = each.key

  bucket = aws_s3_bucket.invocation_bodies[each.key].id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "invocation_bodies" {
  for_each = var.regions

  region = each.key

  bucket                  = aws_s3_bucket.invocation_bodies[each.key].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "invocation_bodies" {
  for_each = var.regions

  region = each.key

  bucket = aws_s3_bucket.invocation_bodies[each.key].id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "invocation_bodies" {
  for_each = var.regions

  region = each.key

  bucket = aws_s3_bucket.invocation_bodies[each.key].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = each.value.data_key_arn
    }
    bucket_key_enabled = true
  }
}

# Invocation content for the retention period. Expiry leaves the content as a noncurrent version,
# which S3 removes a day or more later, as it runs lifecycle rules asynchronously.
resource "aws_s3_bucket_lifecycle_configuration" "invocation_bodies" {
  for_each = var.regions

  region = each.key

  bucket = aws_s3_bucket.invocation_bodies[each.key].id

  rule {
    id     = "expire-invocation-bodies"
    status = "Enabled"

    filter {}

    expiration {
      days = var.invocation_log_retention_in_days
    }

    noncurrent_version_expiration {
      noncurrent_days = 1
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  rule {
    id     = "remove-expired-delete-markers"
    status = "Enabled"

    filter {}

    expiration {
      expired_object_delete_marker = true
    }
  }

  depends_on = [aws_s3_bucket_versioning.invocation_bodies]
}

resource "aws_s3_bucket_policy" "invocation_bodies" {
  for_each = var.regions

  region = each.key

  bucket = aws_s3_bucket.invocation_bodies[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AmazonBedrockLogsWrite"
        Effect    = "Allow"
        Principal = { Service = "bedrock.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.invocation_bodies[each.key].arn}/${local.large_body_prefix}/AWSLogs/${local.account_id}/BedrockModelInvocationLogs/*"
        Condition = {
          StringEquals = { "aws:SourceAccount" = local.account_id }
          ArnLike      = { "aws:SourceArn" = "arn:${local.partition}:bedrock:${each.key}:${local.account_id}:*" }
        }
      },
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = { AWS = "*" }
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.invocation_bodies[each.key].arn, "${aws_s3_bucket.invocation_bodies[each.key].arn}/*"]
        Condition = {
          Bool = { "aws:SecureTransport" = "false" }
        }
      },
    ]
  })

  depends_on = [aws_s3_bucket_public_access_block.invocation_bodies, aws_s3_bucket_ownership_controls.invocation_bodies]
}

# One role for every source Region: IAM is global.
resource "aws_iam_role" "invocation_logging" {
  name                 = var.invocation_logging_role_name
  description          = "Amazon Bedrock writes model invocation logs to this account's invocation log groups"
  path                 = var.role_path
  permissions_boundary = var.permissions_boundary_arn

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "BedrockInThisAccount"
      Effect    = "Allow"
      Principal = { Service = "bedrock.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account_id }
        ArnLike      = { "aws:SourceArn" = local.bedrock_source_arns }
      }
    }]
  })
}

resource "aws_iam_role_policy" "invocation_logging" {
  name = "write-invocation-logs"
  role = aws_iam_role.invocation_logging.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "WriteInvocationLogStreams"
      Effect = "Allow"
      Action = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource = [
        for region, settings in var.regions :
        "arn:${local.partition}:logs:${region}:${local.account_id}:log-group:${settings.invocation_log_group_name}:log-stream:${local.invocation_log_stream}"
      ]
    }]
  })
}

resource "aws_bedrock_model_invocation_logging_configuration" "this" {
  for_each = var.regions

  region = each.key

  logging_config {
    # Every data type: text, image, embedding and video.
    text_data_delivery_enabled      = true
    image_data_delivery_enabled     = true
    embedding_data_delivery_enabled = true
    video_data_delivery_enabled     = true

    cloudwatch_config {
      log_group_name = aws_cloudwatch_log_group.invocations[each.key].name
      role_arn       = aws_iam_role.invocation_logging.arn

      large_data_delivery_s3_config {
        bucket_name = aws_s3_bucket.invocation_bodies[each.key].id
        key_prefix  = local.large_body_prefix
      }
    }
  }

  depends_on = [
    aws_iam_role_policy.invocation_logging,
    aws_s3_bucket_policy.invocation_bodies,
    aws_s3_bucket_server_side_encryption_configuration.invocation_bodies,
    aws_s3_bucket_lifecycle_configuration.invocation_bodies,
  ]
}
