# Adoption of the account's service IAM users (ADR-0012). The `operator` user
# belongs to module.read_only_access (human-access.tf), not to this file.
#
# Terraform never declares a login profile, an access key, or an MFA device
# for these users: each would put a secret in state. Their existing keys stay
# as they are, unmanaged.
locals {
  account_id                 = data.aws_caller_identity.current.account_id
  terraform_state_policy_arn = "arn:aws:iam::${local.account_id}:policy/terraform-state-read-write"
  homelab_state_policy_arn   = "arn:aws:iam::${local.account_id}:policy/homelab-state-read-write"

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
      managed_policies = [aws_iam_policy.homelab_state.arn]
    }
  }
}

# proxmox-opentofu's access to its own state key, and nothing else.
resource "aws_iam_policy" "homelab_state" {
  name = "homelab-state-read-write"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "StateBucketList"
        Effect    = "Allow"
        Action    = "s3:ListBucket"
        Resource  = aws_s3_bucket.terraform_state.arn
        Condition = { StringEquals = { "s3:prefix" = "homelab/terraform.tfstate" } }
      },
      {
        Sid      = "StateObjectReadWrite"
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject"]
        Resource = "${aws_s3_bucket.terraform_state.arn}/homelab/terraform.tfstate"
      },
      {
        Sid      = "StateLockFile"
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.terraform_state.arn}/homelab/terraform.tfstate.tflock"
      },
    ]
  })
}

# The same access for the root state key. Nothing attaches it today.
resource "aws_iam_policy" "terraform_state" {
  name = "terraform-state-read-write"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "StateBucketList"
        Effect    = "Allow"
        Action    = "s3:ListBucket"
        Resource  = aws_s3_bucket.terraform_state.arn
        Condition = { StringEquals = { "s3:prefix" = "terraform.tfstate" } }
      },
      {
        Sid      = "StateObjectReadWrite"
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject"]
        Resource = "${aws_s3_bucket.terraform_state.arn}/terraform.tfstate"
      },
      {
        Sid      = "StateLockFile"
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.terraform_state.arn}/terraform.tfstate.tflock"
      },
    ]
  })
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
  service_user_arns   = [for name in keys(local.service_iam_users) : "arn:aws:iam::${local.account_id}:user/${name}"]
  service_policy_arns = [local.homelab_state_policy_arn]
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
    sid    = "ManageStatePolicies"
    effect = "Allow"
    actions = [
      "iam:CreatePolicy",
      "iam:GetPolicy",
      "iam:DeletePolicy",
      "iam:ListPolicyVersions",
      "iam:GetPolicyVersion",
      "iam:CreatePolicyVersion",
      "iam:DeletePolicyVersion",
      "iam:TagPolicy",
      "iam:UntagPolicy",
    ]
    resources = [local.homelab_state_policy_arn, local.terraform_state_policy_arn]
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
  statement {
    sid    = "ReadStatePolicies"
    effect = "Allow"
    actions = [
      "iam:GetPolicy",
      "iam:ListPolicyVersions",
      "iam:GetPolicyVersion",
    ]
    resources = [local.homelab_state_policy_arn, local.terraform_state_policy_arn]
  }
}
