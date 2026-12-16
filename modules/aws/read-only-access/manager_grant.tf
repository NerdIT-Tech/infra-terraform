# The grant that lets CI's role pair manage this module's user and role
# (ADR-0011). trust-root.tf attaches it to infra-terraform's own pair, by hand.
#
# Every Allow names an exact ARN, never a glob, so a merged PR can't use this
# grant to create or change any other IAM user or role. The ARNs come from
# the same locals the resources' names and policies use, so the grant can't
# drift from what the module manages. The action lists are what the AWS
# provider calls to create, refresh, update, and destroy aws_iam_user,
# aws_iam_user_policy, aws_iam_role, and
# aws_iam_role_policy_attachments_exclusive.
data "aws_iam_policy_document" "manager_grant_apply" {
  statement {
    sid    = "ManageOperatorUser"
    effect = "Allow"
    actions = [
      "iam:CreateUser",
      "iam:GetUser",
      "iam:DeleteUser",
      "iam:TagUser",
      "iam:UntagUser",
      "iam:ListGroupsForUser",
      "iam:PutUserPolicy",
      "iam:GetUserPolicy",
      "iam:DeleteUserPolicy",
    ]
    resources = [local.user_arn]
  }

  # No iam:PutRolePolicy: the module gives the role no inline policy, and one
  # would be a way to widen the role past ReadOnlyAccess. No
  # iam:DeleteRolePolicy either: force_detach_policies calls it only for each
  # inline policy ListRolePolicies returns, and the role has none.
  statement {
    sid    = "ManageReadOnlyRole"
    effect = "Allow"
    actions = [
      "iam:CreateRole",
      "iam:GetRole",
      "iam:UpdateRole",
      "iam:DeleteRole",
      "iam:TagRole",
      "iam:UntagRole",
      "iam:UpdateAssumeRolePolicy",
      "iam:ListRolePolicies",
      "iam:GetRolePolicy",
      "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole",
    ]
    resources = [local.role_arn]
  }

  statement {
    sid    = "AttachOnlyReadOnlyAccess"
    effect = "Allow"
    actions = [
      "iam:AttachRolePolicy",
      "iam:DetachRolePolicy",
    ]
    resources = [local.role_arn]
    condition {
      test     = "ArnEquals"
      variable = "iam:PolicyARN"
      values   = [local.read_only_access_policy_arn]
    }
  }

  # The condition above already limits this grant. This Deny keeps the role
  # read-only even if a later, broader Allow lets the apply role attach
  # policies: an explicit Deny always wins.
  statement {
    sid       = "DenyAttachOtherThanReadOnlyAccess"
    effect    = "Deny"
    actions   = ["iam:AttachRolePolicy"]
    resources = [local.role_arn]
    condition {
      test     = "ArnNotEquals"
      variable = "iam:PolicyARN"
      values   = [local.read_only_access_policy_arn]
    }
  }

  # A console password, access key, or MFA device made by Terraform would put
  # a secret in state and plan output. You create the password and MFA device
  # by hand as root instead.
  statement {
    sid    = "DenyOperatorUserCredentials"
    effect = "Deny"
    actions = [
      "iam:CreateLoginProfile",
      "iam:UpdateLoginProfile",
      "iam:CreateAccessKey",
      "iam:EnableMFADevice",
    ]
    resources = [local.user_arn]
  }

  # IAM authorizes these two actions against the MFA device or group, not the
  # user, so a Deny on the user's ARN wouldn't match them. They're denied on
  # every MFA device and group instead: CI manages neither. A group would let
  # a merged PR give the operator user permissions past assuming the role, and
  # a virtual MFA device's seed would land in state.
  statement {
    sid    = "DenyOperatorUserGroupsAndMfaDevices"
    effect = "Deny"
    actions = [
      "iam:AddUserToGroup",
      "iam:CreateVirtualMFADevice",
    ]
    resources = [
      "arn:aws:iam::${var.account_id}:group/*",
      "arn:aws:iam::${var.account_id}:mfa/*",
    ]
  }
}

# The plan role refreshes the same user and role on every plan, so it needs
# the read-only half of the grant above, on the same exact ARNs.
data "aws_iam_policy_document" "manager_grant_plan" {
  statement {
    sid    = "ReadOperatorUser"
    effect = "Allow"
    actions = [
      "iam:GetUser",
      "iam:GetUserPolicy",
    ]
    resources = [local.user_arn]
  }
  statement {
    sid    = "ReadReadOnlyRole"
    effect = "Allow"
    actions = [
      "iam:GetRole",
      "iam:ListRolePolicies",
      "iam:GetRolePolicy",
      "iam:ListAttachedRolePolicies",
    ]
    resources = [local.role_arn]
  }
}
