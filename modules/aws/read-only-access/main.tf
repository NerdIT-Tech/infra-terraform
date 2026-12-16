# The module never declares a login profile, access key, or virtual MFA device:
# each would put a secret in Terraform state. You set the operator user's
# console password and enroll its MFA device by hand, as root, after the first
# apply.

# Every ARN is built from the inputs, not read off a resource, so
# manager_grant is known at plan time and grants CI exactly these ARNs.
locals {
  user_arn = "arn:aws:iam::${var.account_id}:user/${var.operator_user_name}"
  role_arn = "arn:aws:iam::${var.account_id}:role/${var.role_name}"

  # The role's only managed policy. manager_grant lets CI attach this ARN and
  # no other.
  read_only_access_policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

data "aws_iam_policy_document" "trust" {
  statement {
    sid     = "OperatorUserWithMfa"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = [local.user_arn]
    }

    condition {
      test     = "Bool"
      variable = "aws:MultiFactorAuthPresent"
      values   = ["true"]
    }
  }
}

resource "aws_iam_user" "operator" {
  name = var.operator_user_name
}

resource "aws_iam_role" "read_only" {
  name                 = var.role_name
  assume_role_policy   = data.aws_iam_policy_document.trust.json
  max_session_duration = var.max_session_duration

  # The exclusive attachment's destroy is a no-op, so ReadOnlyAccess is still
  # attached when Terraform deletes the role, and DeleteRole fails with
  # DeleteConflict. This setting makes the provider detach managed policies
  # and delete inline ones first.
  force_detach_policies = true

  # IAM rejects a trust policy whose principal doesn't exist yet, and the trust
  # policy names the user by its built ARN, not a reference.
  depends_on = [aws_iam_user.operator]
}

data "aws_iam_policy_document" "assume_read_only" {
  statement {
    sid       = "AssumeReadOnlyRoleWithMfa"
    effect    = "Allow"
    actions   = ["sts:AssumeRole"]
    resources = [local.role_arn]

    condition {
      test     = "Bool"
      variable = "aws:MultiFactorAuthPresent"
      values   = ["true"]
    }
  }
}

resource "aws_iam_user_policy" "assume_read_only" {
  name   = "assume-${var.role_name}"
  user   = aws_iam_user.operator.name
  policy = data.aws_iam_policy_document.assume_read_only.json
}

# Exclusive, so a policy attached outside Terraform shows up as drift and the
# next apply detaches it.
resource "aws_iam_role_policy_attachments_exclusive" "read_only" {
  role_name   = aws_iam_role.read_only.name
  policy_arns = [local.read_only_access_policy_arn]
}
