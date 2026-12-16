# =============================================================================
# TRUST ROOT -- HAND-APPLIED. CI CANNOT APPLY ANYTHING IN THIS FILE.
# =============================================================================
# RULE: every resource that CI's own credentials or state depend on lives in
# this file, and nowhere else. Resources that CI applies (repositories,
# other repos' role pairs, GitHub App access) must NOT be added here.
#
# What is here:
#   - the shared Terraform state bucket (+ versioning, SSE, public-access
#     block, TLS-only policy)
#   - the GitHub Actions OIDC provider
#   - infra-terraform's OWN plan/apply role pair (module.infra_terraform_roles)
#     and the cross-role policies attached to it, including the
#     DenySelfModification guard
#   - the grants that let CI manage the operator user and read-only role
#     (ADR-0011). The user and role themselves are CI-applied, outside this
#     file.
#
# Why it is hand-applied: if CI could apply these, a merged PR could rewrite
# the roles, trust policies and bucket policy that bound CI itself (ADR-0003,
# ADR-0004). So CI's apply role has no S3-bucket or OIDC permissions, and an
# explicit Deny blocks it from touching its own and the plan role's IAM.
#
# What a reviewer must know: CI's plan role CAN read all of this, so a PR
# that changes anything in this file shows a green, successful plan -- and
# then its apply job fails with AccessDenied. That is the intended guard.
# Apply such a change by hand with admin credentials against this same
# backend, after review, keeping an admin session open (a wrong change to a
# role CI assumes can lock CI out). See ADR-0003, ADR-0004 and
# README.md#changing-the-state-backend.
#
# History: this was once a separate bootstrap/ config, then state-backend.tf.
# Every OTHER repo's role pair comes from the `ci` argument of its
# modules/github-repository call (ADR-0005).
# =============================================================================

data "aws_caller_identity" "current" {}

resource "aws_s3_bucket" "terraform_state" {
  bucket = var.state_bucket_name

  # This bucket holds every repo's Terraform state, including this config's
  # own. Losing it is not recoverable by re-applying, so any plan that would
  # destroy or replace it fails instead. force_destroy is left at its default
  # (false) too, so even an intentional removal can't delete a non-empty
  # bucket. To retire it deliberately, remove this block in a separate,
  # reviewed change first.
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id
  versioning_configuration {
    status = "Enabled"
  }
}

#trivy:ignore:AWS-0132 SSE-S3 (AES256) is a deliberate choice, not an oversight -- see ADR-0003.
resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "terraform_state" {
  bucket                  = aws_s3_bucket.terraform_state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

data "aws_iam_policy_document" "terraform_state_bucket_policy" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.terraform_state.arn, "${aws_s3_bucket.terraform_state.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id
  policy = data.aws_iam_policy_document.terraform_state_bucket_policy.json
}

# --- GitHub Actions OIDC: no long-lived AWS access keys stored as repo
# secrets, matching ADR-0001's stance on GitHub App auth over a PAT.

resource "aws_iam_openid_connect_provider" "github_actions" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  # AWS validates GitHub's OIDC certificate chain against its own trusted CA
  # store, not this value -- the resource still requires it syntactically.
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"]
}

# --- infra-terraform's own plan/apply role pair. Built by the same
# modules/aws/tf-iams module as every other repo's pair (the `ci` argument of
# modules/github-repository), so
# the trust-policy shape (ADR-0004 "@*" wildcards) and state-key/.tflock
# grants have one implementation. WHO applies this still
# differs from other repos: it's hand-applied (ADR-0003, ADR-0004), because
# CI's apply role can't modify its own or the plan role's IAM.
#
# Plan role: read-only, scoped to this repo's own state key (ADR-0004).
# Assumed by terraform-pr.yml (any PR) and terraform-apply.yml's plan job
# (push to main). infra-terraform's plan job declares no `environment:`
# (ADR-0004), so plan_environment stays null and only the pull_request /
# ref:refs/heads/main shapes apply. Apply role: read-write, assumed only by
# the apply job under the required-reviewer `production` environment gate
# (ADR-0002, ADR-0004); apply_refs stays empty.

module "infra_terraform_roles" {
  source = "./modules/aws/tf-iams"

  # Role-pair settings. Only the two required keys are stated: the
  # trust defaults (plan_refs ["main"], apply_refs [], no plan_environment,
  # apply_environment "production") live in modules/aws/tf-iams and are
  # pinned there by the legacy-fixture tests. apply_refs stays empty, so apply
  # trust is the `production` environment gate alone (ADR-0002, ADR-0004).
  config = {
    repo_name  = "infra-terraform"
    state_keys = ["terraform.tfstate"]
  }
  github_owner      = var.github_owner
  oidc_provider_arn = aws_iam_openid_connect_provider.github_actions.arn
  state_bucket_arn  = aws_s3_bucket.terraform_state.arn

  # Extra inline policies are attached by the module, which owns the role
  # names they attach to; their
  # documents are defined below. Policy names are the IAM object names and
  # must not change.
  extra_plan_policies = {
    "read-other-repo-ci-roles" = data.aws_iam_policy_document.plan_reads_other_repo_roles.json
    "read-state-backend"       = data.aws_iam_policy_document.plan_reads_state_backend.json
    "read-read-only-access"    = data.aws_iam_policy_document.plan_reads_read_only_access.json
  }
  extra_apply_policies = {
    "manage-other-repo-ci-roles" = data.aws_iam_policy_document.apply_manages_other_repo_roles.json
    "manage-read-only-access"    = data.aws_iam_policy_document.apply_manages_read_only_access.json
  }
}

# --- IAM management: lets this repo's own CI (via each repo module's `ci`) create and
# maintain every OTHER repo's plan/apply role pair -- without ever being able
# to touch its own. See ADR-0004.

locals {
  # Explicitly excluded from the Allow below (via the Deny statement) so
  # infra-terraform's own CI can never widen its own permissions.
  infra_terraform_own_role_arns = [
    module.infra_terraform_roles.plan_role_arn,
    module.infra_terraform_roles.apply_role_arn,
  ]

  # The "<anything>-plan" / "<anything>-apply" naming convention is defined
  # once, in the module (ADR-0004), and only turned into ARNs here.
  ci_role_arn_patterns = [
    for glob in module.infra_terraform_roles.role_name_globs :
    "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${glob}"
  ]
}

data "aws_iam_policy_document" "apply_manages_other_repo_roles" {
  statement {
    sid    = "ManageOtherRepoCiRoles"
    effect = "Allow"
    actions = [
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:GetRole",
      "iam:TagRole",
      "iam:UntagRole",
      "iam:UpdateAssumeRolePolicy",
      "iam:PutRolePolicy",
      "iam:GetRolePolicy",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
      "iam:DeleteRolePolicy",
    ]
    # Scoped by naming convention, not an AWS-enforced boundary. Before
    # onboarding a repo whose role name would match this pattern in a new
    # way, re-check the DenySelfModification list below (ADR-0004).
    resources = local.ci_role_arn_patterns
  }

  # An explicit Deny always wins over an Allow in the same evaluation, even
  # one from a broader wildcard match above -- this is the security
  # invariant ADR-0004 calls out: infra-terraform's own apply role can
  # create/modify every OTHER repo's role pair, but never its own.
  statement {
    sid    = "DenySelfModification"
    effect = "Deny"
    actions = [
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:TagRole",
      "iam:UntagRole",
      "iam:UpdateAssumeRolePolicy",
      "iam:PutRolePolicy",
      "iam:GetRolePolicy",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
      "iam:DeleteRolePolicy",
    ]
    resources = local.infra_terraform_own_role_arns
  }
}

# infra-terraform's *plan* role needs the read-only half of the same
# access: the tf-iams aws_iam_role/aws_iam_role_policy resources for
# every other repo are refreshed (a Get call) on every plan, not just an
# apply. Read-only, so no Deny-self-modification statement is needed here
# the way the apply role's policy above has one.
data "aws_iam_policy_document" "plan_reads_other_repo_roles" {
  statement {
    sid    = "ReadOtherRepoCiRoles"
    effect = "Allow"
    actions = [
      "iam:GetRole",
      "iam:GetRolePolicy",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
    ]
    resources = local.ci_role_arn_patterns
  }
}

# Since this config now manages the state bucket and OIDC provider itself
# (ADR-0003), every plan refreshes them too, so the plan role needs read-only
# access to both. Read-only: apply of any change here is still hand-only.
# Note s3:ListBucket has to be unconditional for the bucket's HeadBucket
# refresh call -- the prefix-conditioned grant in
# the module's plan state-access policy doesn't cover it -- so the plan role can
# now list (not read) other repos' state key NAMES. It still can't read
# their contents.
data "aws_iam_policy_document" "plan_reads_state_backend" {
  statement {
    sid    = "ReadStateBucketConfig"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
      "s3:GetAccelerateConfiguration",
      "s3:GetBucketAcl",
      "s3:GetBucketCORS",
      "s3:GetBucketLocation",
      "s3:GetBucketLogging",
      "s3:GetBucketObjectLockConfiguration",
      "s3:GetBucketOwnershipControls",
      "s3:GetBucketPolicy",
      "s3:GetBucketPublicAccessBlock",
      "s3:GetBucketRequestPayment",
      "s3:GetBucketTagging",
      "s3:GetBucketVersioning",
      "s3:GetBucketWebsite",
      "s3:GetEncryptionConfiguration",
      "s3:GetLifecycleConfiguration",
      "s3:GetReplicationConfiguration",
    ]
    resources = [aws_s3_bucket.terraform_state.arn]
  }
  statement {
    sid    = "ReadGithubOidcProvider"
    effect = "Allow"
    actions = [
      "iam:GetOpenIDConnectProvider",
      "iam:ListOpenIDConnectProviderTags",
    ]
    resources = [aws_iam_openid_connect_provider.github_actions.arn]
  }
}

# --- Human read-only access: lets this repo's CI create and maintain the
# operator user and the read-only role from modules/aws/read-only-access
# (ADR-0011). The module call lives outside this file, so CI applies it; only
# these grants are hand-applied.

locals {
  # The operator user and read-only role names, defined once. The
  # read-only-access module call uses them too. Neither may end in "-plan" or
  # "-apply", or the per-repo CI role grants above would cover it.
  read_only_access_operator_user_name = "operator"
  read_only_access_role_name          = "read-only"

  # The module isn't called from this file, so these restate its managed_arns
  # format (no IAM path). A precondition on output "read_only_access" in
  # outputs.tf asserts the two lists match.
  read_only_access_user_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:user/${local.read_only_access_operator_user_name}"
  read_only_access_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${local.read_only_access_role_name}"

  read_only_access_policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# Every Allow names an exact ARN, never a glob, so a merged PR can't use this
# grant to create or change any other IAM user or role (ADR-0011). The action
# lists are what the AWS provider calls to create, refresh, update, and
# destroy aws_iam_user, aws_iam_user_policy, aws_iam_role, and
# aws_iam_role_policy_attachments_exclusive.
data "aws_iam_policy_document" "apply_manages_read_only_access" {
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
    resources = [local.read_only_access_user_arn]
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
    resources = [local.read_only_access_role_arn]
  }

  statement {
    sid    = "AttachOnlyReadOnlyAccess"
    effect = "Allow"
    actions = [
      "iam:AttachRolePolicy",
      "iam:DetachRolePolicy",
    ]
    resources = [local.read_only_access_role_arn]
    condition {
      test     = "ArnEquals"
      variable = "iam:PolicyARN"
      values   = [local.read_only_access_policy_arn]
    }
  }

  # The condition above already limits this grant. This Deny keeps the role
  # read-only even if a later, broader Allow lets the apply role attach
  # policies: an explicit Deny always wins (ADR-0011).
  statement {
    sid       = "DenyAttachOtherThanReadOnlyAccess"
    effect    = "Deny"
    actions   = ["iam:AttachRolePolicy"]
    resources = [local.read_only_access_role_arn]
    condition {
      test     = "ArnNotEquals"
      variable = "iam:PolicyARN"
      values   = [local.read_only_access_policy_arn]
    }
  }

  # A console password, access key, or MFA device made by Terraform would put
  # a secret in state and plan output. You create the password and MFA device
  # by hand as root instead (ADR-0011).
  statement {
    sid    = "DenyOperatorUserCredentials"
    effect = "Deny"
    actions = [
      "iam:CreateLoginProfile",
      "iam:UpdateLoginProfile",
      "iam:CreateAccessKey",
      "iam:EnableMFADevice",
    ]
    resources = [local.read_only_access_user_arn]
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
      "arn:aws:iam::${data.aws_caller_identity.current.account_id}:group/*",
      "arn:aws:iam::${data.aws_caller_identity.current.account_id}:mfa/*",
    ]
  }
}

# The plan role refreshes the same user and role on every plan, so it needs
# the read-only half of the grant above, on the same exact ARNs.
data "aws_iam_policy_document" "plan_reads_read_only_access" {
  statement {
    sid    = "ReadOperatorUser"
    effect = "Allow"
    actions = [
      "iam:GetUser",
      "iam:GetUserPolicy",
    ]
    resources = [local.read_only_access_user_arn]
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
    resources = [local.read_only_access_role_arn]
  }
}
