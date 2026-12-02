# Each resource here must fail exactly one custom check in .github/checkov.

resource "aws_iam_role" "root_without_condition" {
  name = "fail-root"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { AWS = "arn:aws:iam::111122223333:root" } }]
  })
}

variable "assume_flag" {
  type = string
}

variable "principal_condition" {
  type = any
}

variable "account_id" {
  type = string
}

# An unresolved sibling block doesn't excuse a resolved role/*.
resource "aws_iam_role" "root_with_role_wildcard_and_unresolved_block" {
  name = "fail-root-role-wildcard-unresolved"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { ArnLike = { "aws:PrincipalArn" = "arn:aws:iam::111122223333:role/*" }, StringEquals = var.principal_condition }
    }]
  })
}

# An unresolved block that can't name principals doesn't stand in for aws:PrincipalArn.
resource "aws_iam_role" "root_with_only_unresolved_bool" {
  name = "fail-root-unresolved-bool"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { Bool = var.assume_flag }
    }]
  })
}

data "aws_iam_policy_document" "bare_account_id" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["111122223333"]
    }
  }
}

resource "aws_iam_role" "root_with_role_wildcard" {
  name = "fail-root-role-wildcard"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { ArnLike = { "aws:PrincipalArn" = ["arn:aws:iam::111122223333:role/deployer", "arn:aws:iam::111122223333:role/*"] } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_excluded_principal" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnNotLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:role/blocked"]
    }
  }
}

data "aws_iam_policy_document" "root_with_user_wildcard" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:user/*"]
    }
  }
}

# A wildcard spelled other than role/* still admits every role in the account.
data "aws_iam_policy_document" "root_with_double_star" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:role/**"]
    }
  }
}

data "aws_iam_policy_document" "root_with_any_arn" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:PrincipalArn"
      values   = ["*"]
    }
  }
}

# Matches every ARN, like * does.
data "aws_iam_policy_document" "root_with_any_string" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:PrincipalArn"
      values   = ["*:*"]
    }
  }
}

# Matches every ARN in the partition.
data "aws_iam_policy_document" "root_with_partial_arn" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:*"]
    }
  }
}

# Matches every role, the wildcard written before the type.
data "aws_iam_policy_document" "root_with_prefixed_role_wildcard" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:*role/*"]
    }
  }
}

# Matches every role with a hyphen in its name: no letter or digit names one.
data "aws_iam_policy_document" "root_with_punctuation_wildcard" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:role/*-*"]
    }
  }
}

# Matches every role: the wildcard follows the type with no slash.
data "aws_iam_policy_document" "root_with_type_prefix_wildcard" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:role*"]
    }
  }
}

# Matches every role: the wildcards hide the type, so the letters left name no one.
resource "aws_iam_role" "root_with_role_inside_wildcards" {
  name = "fail-root-role-inside-wildcards"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { ArnLike = { "aws:PrincipalArn" = "arn:aws:iam::111122223333:*role*" } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_role_inside_wildcards" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:r?le*"]
    }
  }
}

# Matches every role, whichever account the variable holds.
data "aws_iam_policy_document" "root_with_role_inside_wildcards_any_account" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::${var.account_id}:*role*"]
    }
  }
}

# Matches every role in each account that starts with 1111.
data "aws_iam_policy_document" "root_with_partial_account_wildcard" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::1111*:*role*"]
    }
  }
}

# A dynamic condition whose operator can't name principals doesn't stand in for one.
data "aws_iam_policy_document" "root_with_only_dynamic_exclusion" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    dynamic "condition" {
      for_each = var.principal_condition
      content {
        test     = "ArnNotLike"
        variable = "aws:PrincipalArn"
        values   = condition.value
      }
    }
  }
}

# A dynamic condition on another key names no principal either.
data "aws_iam_policy_document" "root_with_only_dynamic_other_key" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    dynamic "condition" {
      for_each = var.principal_condition
      content {
        test     = "StringEquals"
        variable = "aws:SourceAccount"
        values   = condition.value
      }
    }
  }
}

# A dynamic condition doesn't excuse a resolved role/*.
data "aws_iam_policy_document" "root_with_role_wildcard_and_dynamic_condition" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:role/*"]
    }
    dynamic "condition" {
      for_each = var.principal_condition
      content {
        test     = "ArnLike"
        variable = "aws:PrincipalArn"
        values   = condition.value
      }
    }
  }
}

# Matches every principal in the account: the colon before the type is missing.
data "aws_iam_policy_document" "root_with_account_prefix" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333*"]
    }
  }
}

# Matches nearly every ARN: no letter or digit names one.
data "aws_iam_policy_document" "root_with_punctuation_only" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:PrincipalArn"
      values   = ["*-*"]
    }
  }
}

# The provider merges both blocks into one list, so role/* admits every role.
data "aws_iam_policy_document" "root_with_wildcard_in_second_block" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:role/deployer"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:role/*"]
    }
  }
}

# Matches every ARN that holds a dot, such as an SSO role's.
data "aws_iam_policy_document" "root_with_dotted_wildcard" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:PrincipalArn"
      values   = ["*.*"]
    }
  }
}

resource "aws_ram_resource_share" "external_allowed" {
  name                      = "fail-external"
  allow_external_principals = true
}

resource "aws_ecr_repository" "without_lifecycle" {
  name = "fail-without-lifecycle"
}

resource "aws_elasticache_replication_group" "default_subnet_group" {
  replication_group_id = "fail-default-subnet-group"
  description          = "fail"
}
