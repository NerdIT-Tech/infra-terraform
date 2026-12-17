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
#     and the attachment of every policy it holds. The modules that CI
#     applies build their own grants (manager_grant): tf-iams' carries the
#     DenySelfModification guard, and read-only-access' scopes CI to the
#     operator user and read-only role (ADR-0011). CI applies the user, the
#     role, and other repos' role pairs outside this file; only the grants'
#     attachment is here.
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

  # The grants CI's roles hold, attached here so that changing any of them
  # needs a hand-apply. Each AWS module that CI applies builds the grant
  # that manages it, so its scope can't drift from what the module creates:
  #   - this module's own manager_grant: every OTHER repo's role pair, with
  #     the DenySelfModification guard (ADR-0004).
  #   - module.read_only_access's manager_grant: the operator user and the
  #     read-only role, on their exact ARNs (ADR-0011). That module call is
  #     in human-access.tf, so CI applies the user and role.
  # Policy names are the IAM object names and must not change.
  extra_plan_policies = {
    "read-other-repo-ci-roles" = module.infra_terraform_roles.manager_grant.plan
    "read-state-backend"       = data.aws_iam_policy_document.plan_reads_state_backend.json
    "read-read-only-access"    = module.read_only_access.manager_grant.plan
    "read-service-users"       = data.aws_iam_policy_document.service_users_plan.json
  }
  extra_apply_policies = {
    "manage-other-repo-ci-roles" = module.infra_terraform_roles.manager_grant.apply
    "manage-read-only-access"    = module.read_only_access.manager_grant.apply
    "manage-service-users"       = data.aws_iam_policy_document.service_users_apply.json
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
