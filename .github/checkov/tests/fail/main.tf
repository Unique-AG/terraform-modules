# Each resource here must fail exactly one custom check in .github/checkov.

resource "aws_iam_role" "root_without_condition" {
  name = "fail-root"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { AWS = "arn:aws:iam::111122223333:root" } }]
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
