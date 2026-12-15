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
#
# Why it is hand-applied: if CI could apply these, a merged PR could rewrite
# the roles, trust policies and bucket policy that bound CI itself (ADR-0019,
# ADR-0026). So CI's apply role has no S3-bucket or OIDC permissions, and an
# explicit Deny blocks it from touching its own and the plan role's IAM.
#
# What a reviewer must know: CI's plan role CAN read all of this, so a PR
# that changes anything in this file shows a green, successful plan -- and
# then its apply job fails with AccessDenied. That is the intended guard.
# Apply such a change by hand with admin credentials against this same
# backend, after review, keeping an admin session open (a wrong change to a
# role CI assumes can lock CI out). See ADR-0026, ADR-0027, ADR-0028 and
# README.md#changing-the-state-backend.
#
# History: this was a separate bootstrap/ config until ADR-0026, then
# state-backend.tf until ADR-0028. Every OTHER repo's role pair is generated
# by ci-roles.tf (ADR-0019).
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

#trivy:ignore:AWS-0132 SSE-S3 (AES256) is a deliberate choice, not an oversight -- see ADR-0011.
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
# modules/aws/tf-iams module as every other repo's pair (ci-roles.tf), so
# the trust-policy shape (ADR-0013 "@*" wildcards) and state-key/.tflock
# grants have one implementation -- see ADR-0027. WHO applies this still
# differs from other repos: it's hand-applied (ADR-0019/ADR-0026), because
# CI's apply role can't modify its own or the plan role's IAM.
#
# Plan role: read-only, scoped to this repo's own state key (ADR-0017).
# Assumed by terraform-pr.yml (any PR) and terraform-apply.yml's plan job
# (push to main). infra-terraform's plan job declares no `environment:`
# (ADR-0012), so plan_environment stays null and only the pull_request /
# ref:refs/heads/main shapes apply. Apply role: read-write, assumed only by
# the apply job under the required-reviewer `production` environment gate
# (ADR-0003/ADR-0012); apply_refs stays empty.

module "infra_terraform_roles" {
  source = "./modules/aws/tf-iams"

  # Role-pair settings (ADR-0036). Only the two required keys are stated: the
  # trust defaults (plan_refs ["main"], apply_refs [], no plan_environment,
  # apply_environment "production") live in modules/aws/tf-iams and are
  # pinned there by the legacy-fixture tests. apply_refs stays empty, so apply
  # trust is the `production` environment gate alone (ADR-0003/ADR-0012).
  config = {
    repo_name  = "infra-terraform"
    state_keys = ["terraform.tfstate"]
  }
  github_owner      = var.github_owner
  oidc_provider_arn = aws_iam_openid_connect_provider.github_actions.arn
  state_bucket_arn  = aws_s3_bucket.terraform_state.arn

  # Extra inline policies are attached by the module (ADR-0033); their
  # documents are defined below. Policy names are the IAM object names and
  # must not change.
  extra_plan_policies = {
    "read-other-repo-ci-roles" = data.aws_iam_policy_document.plan_reads_other_repo_roles.json
    "read-state-backend"       = data.aws_iam_policy_document.plan_reads_state_backend.json
  }
  extra_apply_policies = {
    "manage-other-repo-ci-roles" = data.aws_iam_policy_document.apply_manages_other_repo_roles.json
  }
}

# State-only moves. The four role/state-policy moves target the module's
# pre-ADR-0032 addresses (aws_iam_role.plan, aws_iam_role_policy.plan_state_access,
# and the `apply` equivalents), NOT the final `this[...]`/`state_access[...]`
# addresses: the module's own `moved` blocks apply to every instance of it,
# including infra_terraform_roles, and already move those to the final
# addresses. Targeting the final address here too gives one destination two
# sources, and plan fails with "Ambiguous move statements" (ADR-0033). The
# `extra[...]` policies are new in the module, so they go straight to the
# final address. Keep these until the hand-apply has happened.
moved {
  from = aws_iam_role.infra_terraform_plan
  to   = module.infra_terraform_roles.aws_iam_role.plan
}

moved {
  from = aws_iam_role_policy.infra_terraform_plan_state_access
  to   = module.infra_terraform_roles.aws_iam_role_policy.plan_state_access
}

moved {
  from = aws_iam_role.infra_terraform_apply
  to   = module.infra_terraform_roles.aws_iam_role.apply
}

moved {
  from = aws_iam_role_policy.infra_terraform_apply_state_access
  to   = module.infra_terraform_roles.aws_iam_role_policy.apply_state_access
}

moved {
  from = aws_iam_role_policy.apply_manages_other_repo_roles
  to   = module.infra_terraform_roles.aws_iam_role_policy.extra["apply/manage-other-repo-ci-roles"]
}

moved {
  from = aws_iam_role_policy.plan_reads_other_repo_roles
  to   = module.infra_terraform_roles.aws_iam_role_policy.extra["plan/read-other-repo-ci-roles"]
}

moved {
  from = aws_iam_role_policy.plan_reads_state_backend
  to   = module.infra_terraform_roles.aws_iam_role_policy.extra["plan/read-state-backend"]
}

# --- IAM management: lets this repo's own CI (via ci-roles.tf) create and
# maintain every OTHER repo's plan/apply role pair -- without ever being able
# to touch its own. See ADR-0019.

locals {
  # Explicitly excluded from the Allow below (via the Deny statement) so
  # infra-terraform's own CI can never widen its own permissions.
  infra_terraform_own_role_arns = [
    module.infra_terraform_roles.plan_role_arn,
    module.infra_terraform_roles.apply_role_arn,
  ]

  # The "<anything>-plan" / "<anything>-apply" naming convention is defined
  # once, in the module (ADR-0033), and only turned into ARNs here.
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
    # Scoped by naming convention, not an AWS-enforced boundary -- see
    # ADR-0019's Consequences for what onboarding a repo whose role name
    # would collide with this pattern requires double-checking first.
    resources = local.ci_role_arn_patterns
  }

  # An explicit Deny always wins over an Allow in the same evaluation, even
  # one from a broader wildcard match above -- this is the security
  # invariant ADR-0019 calls out: infra-terraform's own apply role can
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
# access: ci-roles.tf's aws_iam_role/aws_iam_role_policy resources for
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
# (ADR-0026), every plan refreshes them too, so the plan role needs read-only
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
