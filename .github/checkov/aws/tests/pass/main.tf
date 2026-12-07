# Each resource here must pass the custom checks in .github/checkov.

variable "account_id" {
  type = string
}

variable "condition_key" {
  type = string
}

variable "condition_keys" {
  type = set(string)
}

variable "condition_namespace" {
  type = string
}

variable "condition_test" {
  type = string
}

variable "conditions" {
  type = list(object({ variable = string, values = list(string) }))
}

variable "principal_arns" {
  type = list(string)
}

variable "principal_condition" {
  type = any
}

variable "role_path" {
  type = string
}

variable "use_principal_arn" {
  type = bool
}

resource "aws_iam_role" "root_with_named_principals" {
  name = "pass-root-with-principal-arn"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { ArnLike = { "aws:PrincipalArn" = "arn:aws:iam::111122223333:role/*-terraform-execution" } }
    }]
  })
}

resource "aws_iam_role" "service_principal" {
  name = "pass-service"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "vpc-flow-logs.amazonaws.com" } }]
  })
}

data "aws_iam_policy_document" "root_with_named_principals" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:role/*-terraform-execution"]
    }
  }
}

# Every value names something: a role, and the roles under one path.
resource "aws_iam_role" "root_with_role_and_path" {
  name = "pass-root-with-role-and-path"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { ArnEquals = { "aws:PrincipalArn" = ["arn:aws:iam::111122223333:role/deployer", "arn:aws:iam::111122223333:role/ci/*"] } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_role_and_path" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:role/deployer", "arn:aws:iam::111122223333:role/ci/*"]
    }
  }
}

# checkov can't resolve these, so the check can't judge them and passes them.
resource "aws_iam_role" "root_with_unresolved_principal_block" {
  name = "pass-root-unresolved-principal-block"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { ArnLike = var.principal_condition }
    }]
  })
}

resource "aws_iam_role" "root_with_unresolved_operator" {
  name = "pass-root-unresolved-operator"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { (var.condition_test) = var.principal_condition }
    }]
  })
}

data "aws_iam_policy_document" "root_with_unresolved_values" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = var.principal_arns
    }
  }
}

data "aws_iam_policy_document" "root_with_unresolved_test" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = var.condition_test
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:role/deployer"]
    }
  }
}

# A role named user, and every role under one path, are named.
data "aws_iam_policy_document" "root_with_type_word_names" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:role/user", "arn:aws:iam::111122223333:role/aws-reserved/sso.amazonaws.com/*"]
    }
  }
}

resource "aws_iam_role" "deployers" {
  count = 2
  name  = "pass-deployer-${count.index}"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "ec2.amazonaws.com" } }]
  })
}

# checkov leaves a splat unresolved, and its [*] is no wildcard.
data "aws_iam_policy_document" "root_with_splat_values" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = aws_iam_role.deployers[*].arn
    }
  }
}

# A function around the splat leaves it unresolved too.
data "aws_iam_policy_document" "root_with_wrapped_splat_values" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = tolist(aws_iam_role.deployers[*].arn)
    }
  }
}

# checkov leaves an interpolation and a call unresolved, so a wildcard after either passes unjudged.
data "aws_iam_policy_document" "root_with_unresolved_prefixes" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["${var.role_path}/*", "${trimsuffix(aws_iam_role.deployers[0].arn, "-0")}/*"]
    }
  }
}

data "aws_iam_policy_document" "root_with_dynamic_condition" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    dynamic "condition" {
      for_each = var.principal_arns
      content {
        test     = "ArnLike"
        variable = "aws:PrincipalArn"
        values   = [condition.value]
      }
    }
  }
}

# A key with no colon is an expression: a dynamic block's iterator, each.value.
data "aws_iam_policy_document" "root_with_dynamic_condition_key" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    dynamic "condition" {
      for_each = var.conditions
      content {
        test     = "ArnLike"
        variable = condition.value.variable
        values   = condition.value.values
      }
    }
  }
}

resource "aws_iam_role" "root_with_each_value_key" {
  for_each = var.condition_keys
  name     = "pass-root-each-value-key-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { ArnLike = { (each.value) = "arn:aws:iam::111122223333:role/deployer" } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_each_value_key" {
  for_each = var.condition_keys
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = each.value
      values   = ["arn:aws:iam::111122223333:role/deployer"]
    }
  }
}

resource "aws_iam_role" "root_with_unresolved_condition_key" {
  name = "pass-root-unresolved-condition-key"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { ArnLike = { (var.condition_key) = "arn:aws:iam::111122223333:role/deployer" } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_unresolved_condition_key" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = var.condition_key
      values   = ["arn:aws:iam::111122223333:role/deployer"]
    }
  }
}

# checkov leaves a conditional key unresolved, colons and all.
data "aws_iam_policy_document" "root_with_conditional_condition_key" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = var.use_principal_arn ? "aws:PrincipalArn" : "aws:SourceArn"
      values   = ["arn:aws:iam::111122223333:role/deployer"]
    }
  }
}

# A key that is a call as a whole could still be aws:PrincipalArn.
resource "aws_iam_role" "root_with_function_condition_key" {
  name = "pass-root-function-condition-key"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { ArnLike = { (lower(var.condition_key)) = "arn:aws:iam::111122223333:role/deployer" } }
    }]
  })
}

data "aws_iam_policy_document" "root_with_function_condition_key" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = lower(var.condition_key)
      values   = ["arn:aws:iam::111122223333:role/deployer"]
    }
  }
}

# An interpolation in a key's namespace leaves the key unresolved too.
data "aws_iam_policy_document" "root_with_interpolated_key_namespace" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "${var.condition_namespace}:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:role/deployer"]
    }
  }
}

# A wildcard inside a name still names roles, whichever account the variable holds.
data "aws_iam_policy_document" "root_with_name_wildcard_any_account" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::${var.account_id}:role/ci-*"]
    }
  }
}

# A name suffix names the roles and users that end with it, even one that ends in role.
data "aws_iam_policy_document" "root_with_name_suffix" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:PrincipalArn"
      values   = ["*-admin", "*role"]
    }
  }
}

resource "aws_ram_resource_share" "org_only" {
  name                      = "pass-org-only"
  allow_external_principals = false
}

# The provider defaults allow_external_principals to false.
resource "aws_ram_resource_share" "org_only_by_default" {
  name = "pass-org-only-by-default"
}

resource "aws_ecr_repository" "with_lifecycle" {
  name = "pass-with-lifecycle"
}

resource "aws_ecr_lifecycle_policy" "with_lifecycle" {
  repository = aws_ecr_repository.with_lifecycle.name
  policy     = jsonencode({ rules = [] })
}

resource "aws_elasticache_replication_group" "own_subnet_group" {
  replication_group_id = "pass-own-subnet-group"
  description          = "pass"
  subnet_group_name    = "pass-subnets"
}

# A role path may hold colons; a path-scoped wildcard below one names its roles.
resource "aws_iam_role" "root_with_colon_role_path" {
  name = "pass-root-with-colon-role-path"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = { ArnLike = { "aws:PrincipalArn" = "arn:aws:iam::111122223333:role/team:/*" } }
    }]
  })
}

# A Not operator names no one, so it can't outweigh an allow-list checkov can't resolve.
resource "aws_iam_role" "root_with_unresolved_allow_and_resolved_deny" {
  name = "pass-root-unresolved-allow-resolved-deny"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::111122223333:root" }
      Condition = {
        ArnLike    = { "aws:PrincipalArn" = var.principal_arns }
        ArnNotLike = { "aws:PrincipalArn" = "arn:aws:iam::111122223333:role/blocked" }
      }
    }]
  })
}

data "aws_iam_policy_document" "root_with_unresolved_allow_and_resolved_deny" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::111122223333:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = var.principal_arns
    }
    condition {
      test     = "ArnNotLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::111122223333:role/blocked"]
    }
  }
}
