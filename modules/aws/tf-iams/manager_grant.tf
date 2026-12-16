# The grant that lets one role pair manage every OTHER role pair this module
# builds, without ever touching itself (ADR-0004). Only the pair that applies
# the config holding the others attaches it: infra-terraform's own, in
# trust-root.tf, through extra_plan_policies and extra_apply_policies.
#
# Every ARN here is built from inputs and constants, never read off a
# resource. So the documents are known at plan time, and feeding them back
# into this module's extra_*_policies causes no dependency cycle.
locals {
  # An IAM role can trust only an OIDC provider in its own account, so the
  # provider's ARN carries the roles' account ID:
  # arn:aws:iam::<account>:oidc-provider/<url>.
  account_id = split(":", var.oidc_provider_arn)[4]

  # The naming convention, once: "<repo_name>-plan" and "<repo_name>-apply",
  # and the globs that match every pair's roles, plan first then apply.
  role_names      = { for kind, role in local.roles : kind => "${local.config.repo_name}-${role.role_suffix}" }
  role_name_globs = [for kind in ["plan", "apply"] : "*-${local.roles[kind].role_suffix}"]

  managed_role_arns = [for glob in local.role_name_globs : "arn:aws:iam::${local.account_id}:role/${glob}"]
  own_role_arns     = [for kind in ["plan", "apply"] : "arn:aws:iam::${local.account_id}:role/${local.role_names[kind]}"]
}

data "aws_iam_policy_document" "manager_grant_apply" {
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
    # onboarding a repo whose role name would match these globs in a new
    # way, re-check the DenySelfModification list below (ADR-0004).
    resources = local.managed_role_arns
  }

  # An explicit Deny always wins over an Allow in the same evaluation, even
  # one from the broader glob match above. This is the security invariant
  # ADR-0004 calls out: the pair that holds this grant can create and change
  # every OTHER pair, but never its own.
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
    resources = local.own_role_arns
  }
}

# The plan role refreshes every other pair's aws_iam_role and
# aws_iam_role_policy on each plan, so it needs the read-only half of the
# grant above. Read-only, so it needs no DenySelfModification statement.
data "aws_iam_policy_document" "manager_grant_plan" {
  statement {
    sid    = "ReadOtherRepoCiRoles"
    effect = "Allow"
    actions = [
      "iam:GetRole",
      "iam:GetRolePolicy",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
    ]
    resources = local.managed_role_arns
  }
}
