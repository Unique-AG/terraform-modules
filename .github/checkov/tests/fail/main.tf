# Each resource here must fail exactly one custom check in .github/checkov.

variable "arn_prefix" {
  type = string
}

variable "assume_flag" {
  type = string
}

variable "principal_condition" {
  type = any
}

variable "extra_principals" {
  type = list(string)
}

variable "tag_key" {
  type = string
}

variable "extra_principal" {
  type = string
}

variable "tag_keys" {
  type = map(string)
}

resource "aws_iam_role" "root_without_condition" {
  name = "fail-root"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { AWS = "arn:aws:iam::111122223333:root" } }]
  })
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

# Nor does an unresolved aws:PrincipalArn value.
resource "aws_iam_role" "root_with_role_wildcard_and_unresolved_value" {
  name = "fail-root-role-wildcard-unresolved-value"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = {
        ArnLike    = { "aws:PrincipalArn" = "arn:aws:iam::111122223333:role/*" }
        StringLike = { "aws:PrincipalArn" = var.extra_principals }
      }
    }]
  })
}

data "aws_iam_policy_document" "root_with_role_wildcard_and_unresolved_value" {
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
    condition {
      test     = "StringLike"
      variable = "aws:PrincipalArn"
      values   = var.extra_principals
    }
  }
}

# checkov renders an unresolved reference as bare text, such as `var.extra_principal`.
resource "aws_iam_role" "root_with_role_wildcard_and_bare_reference" {
  name = "fail-root-role-wildcard-bare-reference"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = {
        ArnLike    = { "aws:PrincipalArn" = "arn:aws:iam::111122223333:role/*" }
        StringLike = { "aws:PrincipalArn" = var.extra_principal }
      }
    }]
  })
}

data "aws_iam_policy_document" "root_with_role_wildcard_and_bare_reference" {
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
    condition {
      test     = "StringLike"
      variable = "aws:PrincipalArn"
      values   = [var.extra_principal]
    }
  }
}

# A block checkov resolved to [] doesn't vanish when blocks with the same test merge.
data "aws_iam_policy_document" "root_with_role_wildcard_and_empty_block" {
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
    condition {
      test     = "StringLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:role/deploy"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:PrincipalArn"
      values   = var.extra_principals
    }
  }
}

# An OIDC provider's key is a resolved key, not an expression, even with slashes in its namespace.
resource "aws_iam_role" "root_with_oidc_key_only" {
  name = "fail-root-oidc-key-only"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { StringEqualsIfExists = { "oidc.eks.us-east-1.amazonaws.com/id/EXAMPLE:sub" = "system:serviceaccount:ns:sa" } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_oidc_key_only" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringEqualsIfExists"
      variable = "oidc.eks.us-east-1.amazonaws.com/id/EXAMPLE:sub"
      values   = ["system:serviceaccount:ns:sa"]
    }
  }
}

# Any character outside expression syntax may be in a key, such as `~` in an OIDC issuer's path.
resource "aws_iam_role" "root_with_oidc_tilde_key_only" {
  name = "fail-root-oidc-tilde-key-only"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { StringEqualsIfExists = { "idp.example.com/~tenant:sub" = "deployer" } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_oidc_tilde_key_only" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringEqualsIfExists"
      variable = "idp.example.com/~tenant:sub"
      values   = ["deployer"]
    }
  }
}

# A key whose literal text rules out aws:PrincipalArn is judged, whatever a reference in it holds.
resource "aws_iam_role" "root_with_reference_like_tag_key_only" {
  name = "fail-root-reference-like-tag-key-only"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { StringEqualsIfExists = { "aws:PrincipalTag/var.team" = "deployer" } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_reference_like_tag_key_only" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringEqualsIfExists"
      variable = "aws:PrincipalTag/var.team"
      values   = ["deployer"]
    }
  }
}

resource "aws_iam_role" "root_with_unresolved_tag_key_only" {
  name = "fail-root-unresolved-tag-key-only"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { StringEqualsIfExists = { "aws:PrincipalTag/${var.tag_key}" = "deployer" } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_unresolved_tag_key_only" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringEqualsIfExists"
      variable = "aws:PrincipalTag/${var.tag_key}"
      values   = ["deployer"]
    }
  }
}

# A call inside the interpolation doesn't hide the key's fixed aws:PrincipalTag/ start.
resource "aws_iam_role" "root_with_function_tag_key_only" {
  name = "fail-root-function-tag-key-only"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { StringEqualsIfExists = { "aws:PrincipalTag/${lower(var.tag_key)}" = "deployer" } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_function_tag_key_only" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringEqualsIfExists"
      variable = "aws:PrincipalTag/${lower(var.tag_key)}"
      values   = ["deployer"]
    }
  }
}

# A call after a fixed namespace doesn't hide it either; a role renders the call bare.
resource "aws_iam_role" "root_with_namespace_function_key_only" {
  name = "fail-root-namespace-function-key-only"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { StringEqualsIfExists = { "sts:${lower(var.tag_key)}" = "deployer" } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_namespace_function_key_only" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringEqualsIfExists"
      variable = "sts:${lower(var.tag_key)}"
      values   = ["deployer"]
    }
  }
}

# Nor does a call before fixed text hide the text after it.
resource "aws_iam_role" "root_with_function_namespace_tag_key_only" {
  name = "fail-root-function-namespace-tag-key-only"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { StringEqualsIfExists = { "${lower(var.tag_key)}:PrincipalTag/team" = "deployer" } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_function_namespace_tag_key_only" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringEqualsIfExists"
      variable = "${lower(var.tag_key)}:PrincipalTag/team"
      values   = ["deployer"]
    }
  }
}

# Fixed text between expressions stays too; a role renders this key as var.tag_key:PrincipalTag/lower(...).
resource "aws_iam_role" "root_with_text_between_expressions_key_only" {
  name = "fail-root-text-between-expressions-key-only"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { StringEqualsIfExists = { "${var.tag_key}:PrincipalTag/${lower(var.tag_key)}" = "deployer" } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_text_between_expressions_key_only" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringEqualsIfExists"
      variable = "${var.tag_key}:PrincipalTag/${lower(var.tag_key)}"
      values   = ["deployer"]
    }
  }
}

# Each call matches only itself; a role renders this key as lower(...):PrincipalTag/upper(...).
resource "aws_iam_role" "root_with_text_between_functions_key_only" {
  name = "fail-root-text-between-functions-key-only"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { StringEqualsIfExists = { "${lower(var.tag_key)}:PrincipalTag/${upper(var.tag_key)}" = "deployer" } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_text_between_functions_key_only" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringEqualsIfExists"
      variable = "${lower(var.tag_key)}:PrincipalTag/${upper(var.tag_key)}"
      values   = ["deployer"]
    }
  }
}

# So does each index, rendered in a role as var.tag_keys["ns"]:PrincipalTag/var.tag_keys["team"].
resource "aws_iam_role" "root_with_text_between_indexes_key_only" {
  name = "fail-root-text-between-indexes-key-only"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { StringEqualsIfExists = { "${var.tag_keys["ns"]}:PrincipalTag/${var.tag_keys["team"]}" = "deployer" } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_text_between_indexes_key_only" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringEqualsIfExists"
      variable = "${var.tag_keys["ns"]}:PrincipalTag/${var.tag_keys["team"]}"
      values   = ["deployer"]
    }
  }
}

# A document keeps the interpolation in a key with no colon, so its fixed end is judged.
data "aws_iam_policy_document" "root_with_interpolated_colonless_key_only" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringEqualsIfExists"
      variable = "${var.tag_key}team"
      values   = ["deployer"]
    }
  }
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

# Tag keys may hold colons and spaces; neither makes one an unresolved key.
resource "aws_iam_role" "root_with_only_colon_tag_key" {
  name = "fail-root-colon-tag-key"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { StringEquals = { "aws:PrincipalTag/unique:team" = "platform" } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_only_spaced_tag_key" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:PrincipalTag/cost center"
      values   = ["platform"]
    }
  }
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

# Matches every role, whatever ARN prefix the variable holds.
data "aws_iam_policy_document" "root_with_role_inside_wildcards_any_prefix" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["${var.arn_prefix}:*role*"]
    }
  }
}

# Matches every role in each account that starts with 11 and ends with 22.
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
      values   = ["arn:aws:iam::11*22:*role*"]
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

# Matches every principal in each account that starts with 1111.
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
      values   = ["arn:aws:iam::1111*"]
    }
  }
}

# Matches every principal in each account whose id starts with 11 and has 33 later, such as 111122223333.
data "aws_iam_policy_document" "root_with_split_account_wildcard" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::11*33*"]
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
