# Adoption of the account's service IAM users (ADR-0012). The `operator` user
# belongs to module.read_only_access (human-access.tf), not to this file.
#
# Terraform never declares a login profile, an access key, or an MFA device
# for these users: each would put a secret in state. Their existing keys stay
# as they are, unmanaged.
locals {
  service_iam_users = {
    github-terraform = {
      # A tag already on the live user. The key is an access key ID, so don't
      # rely on it; it's declared so the import plans no change.
      tags             = { AKIARUERQG5VYX27H5WU = "github-terraform" }
      managed_policies = []
    }
    proxmox-ansible = {
      tags             = {}
      managed_policies = []
    }
    proxmox-opentofu = {
      tags             = {}
      managed_policies = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/homelab-state-read-write"]
    }
  }
}

resource "aws_iam_user" "service" {
  for_each = local.service_iam_users

  name = each.key
  tags = each.value.tags
}

# Exclusive, so a policy attached outside Terraform shows up as drift and the
# next apply detaches it.
resource "aws_iam_user_policy_attachments_exclusive" "service" {
  for_each = local.service_iam_users

  user_name   = aws_iam_user.service[each.key].name
  policy_arns = each.value.managed_policies
}

# The grant that lets CI's role pair manage exactly these users. Every ARN is
# exact, never a glob, so a merged PR can't use it to touch another user.
# trust-root.tf attaches it to CI's roles, by hand.
locals {
  service_user_arns   = [for name in keys(local.service_iam_users) : "arn:aws:iam::${data.aws_caller_identity.current.account_id}:user/${name}"]
  service_policy_arns = distinct(flatten([for u in local.service_iam_users : u.managed_policies]))
}

data "aws_iam_policy_document" "service_users_apply" {
  statement {
    sid    = "ManageServiceUsers"
    effect = "Allow"
    actions = [
      "iam:CreateUser",
      "iam:GetUser",
      "iam:DeleteUser",
      "iam:TagUser",
      "iam:UntagUser",
      "iam:ListUserTags",
      "iam:ListGroupsForUser",
      "iam:ListAttachedUserPolicies",
    ]
    resources = local.service_user_arns
  }

  statement {
    sid       = "AttachOnlyDeclaredPolicies"
    effect    = "Allow"
    actions   = ["iam:AttachUserPolicy", "iam:DetachUserPolicy"]
    resources = local.service_user_arns
    condition {
      test     = "ArnEquals"
      variable = "iam:PolicyARN"
      values   = local.service_policy_arns
    }
  }

  statement {
    sid       = "DenyServiceUserCredentials"
    effect    = "Deny"
    actions   = ["iam:CreateLoginProfile", "iam:UpdateLoginProfile", "iam:CreateAccessKey", "iam:EnableMFADevice"]
    resources = local.service_user_arns
  }
}

data "aws_iam_policy_document" "service_users_plan" {
  statement {
    sid    = "ReadServiceUsers"
    effect = "Allow"
    actions = [
      "iam:GetUser",
      "iam:ListUserTags",
      "iam:ListGroupsForUser",
      "iam:ListAttachedUserPolicies",
    ]
    resources = local.service_user_arns
  }
}
