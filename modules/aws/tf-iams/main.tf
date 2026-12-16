# ARNs for the sub claim's fixed shapes are built here rather than passed in
# pre-formatted, so callers only ever hand this module raw inputs (branch
# names, environment names, workflow file names) -- see ADR-0004 for why the
# "@*" wildcards after the org and repo names are required, not cosmetic.
locals {
  # The only place the optional config keys' defaults are written, so callers and
  # validations never restate them.
  config_defaults = {
    plan_refs         = ["main"]
    apply_refs        = []
    plan_environment  = null
    apply_environment = "production"
    plan_workflows    = []
    apply_workflows   = []
  }
  config = merge(local.config_defaults, var.config)

  # ADR-0035: the PR plan lock is a second object next to each state key,
  # separate from terraform's own .tflock so neither can clobber the other.
  plan_lock_keys = [for key in local.config.state_keys : "${key}.planlock"]
  plan_lock_arns = [for key in local.config.state_keys : "${var.state_bucket_arn}/${key}.planlock"]

  # Required keys (no default). The values are type exemplars only; they are
  # never merged into local.config. Adding a key here or to config_defaults is
  # all the validations on var.config need: they derive the allowed keys and
  # their kinds from these two maps.
  config_required = {
    repo_name  = ""
    state_keys = []
  }
  config_allowed_keys = sort(concat(keys(local.config_required), keys(local.config_defaults)))
  # Kind of each key, read off its exemplar/default: null is "string or null",
  # a list is a list of strings, anything else a non-null string.
  config_key_kinds = {
    for k, v in merge(local.config_required, local.config_defaults) :
    k => v == null ? "nullable_string" : can(tolist(v)) ? "list" : "string"
  }

  state_object_arns   = [for key in local.config.state_keys : "${var.state_bucket_arn}/${key}"]
  state_lockfile_arns = [for key in local.config.state_keys : "${var.state_bucket_arn}/${key}.tflock"]

  repo_sub_prefix = "repo:${var.github_owner}@*/${local.config.repo_name}@*"

  # `pull_request` is always trusted for plan -- every PR's plan job runs
  # regardless of branch. plan_refs adds push-triggered branches (e.g. the
  # apply pipeline's own plan job, which runs on push to main);
  # plan_environment adds an environment-based pattern alongside these, not
  # instead of them (ADR-0004) -- a plan job might run other triggers that
  # never declare an environment.
  plan_sub_values = concat(
    ["${local.repo_sub_prefix}:pull_request"],
    [for branch in local.config.plan_refs : "${local.repo_sub_prefix}:ref:refs/heads/${branch}"],
    local.config.plan_environment != null ? ["${local.repo_sub_prefix}:environment:${local.config.plan_environment}"] : []
  )

  # apply_refs is opt-in and empty by default -- see its warning in
  # variables.tf. Unlike plan, apply has no unconditional pattern: apply
  # trust is environment-only unless a repo explicitly widens it.
  apply_sub_values = concat(
    ["${local.repo_sub_prefix}:environment:${local.config.apply_environment}"],
    [for branch in local.config.apply_refs : "${local.repo_sub_prefix}:ref:refs/heads/${branch}"]
  )
  plan_workflow_patterns  = [for wf in local.config.plan_workflows : "${var.github_owner}/${local.config.repo_name}/.github/workflows/${wf}@*"]
  apply_workflow_patterns = [for wf in local.config.apply_workflows : "${var.github_owner}/${local.config.repo_name}/.github/workflows/${wf}@*"]

  # The one definition both role kinds are generated from, so the
  # two roles can't drift apart. Keys
  # are the role kind and are part of resource addresses
  # (aws_iam_role.this["plan"]) -- renaming one is a state move.
  #   role_suffix      -> role name "<repo_name>-<role_suffix>"
  #   sub_values       -> token ...:sub patterns the trust policy allows
  #   workflow_patterns-> optional job_workflow_ref patterns (empty = none)
  #   policy_name      -> name of the inline state-access policy
  #   object_sid/object_actions -> the only statement that differs between
  #                       plan (read) and apply (read-write) state access
  roles = {
    plan = {
      role_suffix       = "plan"
      sub_values        = local.plan_sub_values
      workflow_patterns = local.plan_workflow_patterns
      policy_name       = "terraform-state-read"
      object_sid        = "StateObjectRead"
      object_actions    = ["s3:GetObject"]
    }
    apply = {
      role_suffix       = "apply"
      sub_values        = local.apply_sub_values
      workflow_patterns = local.apply_workflow_patterns
      policy_name       = "terraform-state-read-write"
      object_sid        = "StateObjectReadWrite"
      object_actions    = ["s3:GetObject", "s3:PutObject"]
    }
  }
}

data "aws_iam_policy_document" "trust" {
  for_each = local.roles

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = each.value.sub_values
    }
    dynamic "condition" {
      for_each = length(each.value.workflow_patterns) > 0 ? [1] : []
      content {
        test     = "StringLike"
        variable = "token.actions.githubusercontent.com:job_workflow_ref"
        values   = each.value.workflow_patterns
      }
    }
  }
}

resource "aws_iam_role" "this" {
  for_each = local.roles

  name               = "${local.config.repo_name}-${each.value.role_suffix}"
  assume_role_policy = data.aws_iam_policy_document.trust[each.key].json
}

data "aws_iam_policy_document" "state_access" {
  for_each = local.roles

  statement {
    sid       = "StateBucketList"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [var.state_bucket_arn]
    condition {
      test     = "StringEquals"
      variable = "s3:prefix"
      values   = local.config.state_keys
    }
  }
  statement {
    sid       = each.value.object_sid
    effect    = "Allow"
    actions   = each.value.object_actions
    resources = local.state_object_arns
  }
  statement {
    sid       = "StateLockFile"
    effect    = "Allow"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = local.state_lockfile_arns
  }
  statement {
    sid       = "PlanLockFile"
    effect    = "Allow"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = local.plan_lock_arns
  }
  # Without s3:ListBucket, S3 answers a read of a *missing* key with 403
  # AccessDenied instead of 404 NoSuchKey, so the plan-lock action couldn't
  # tell "no lock" from "no access". A bare GetObject carries no s3:prefix,
  # so StateBucketList's StringEquals can't match it; hence IfExists.
  # Known widening (ADR-0035): IfExists also passes a ListBucket call with no
  # prefix at all, so both roles can list the *key names* in the shared state
  # bucket. It does not grant reads: GetObject stays limited to this repo's
  # own state, .tflock and .planlock objects.
  statement {
    sid       = "PlanLockExistenceCheck"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [var.state_bucket_arn]
    condition {
      test     = "StringEqualsIfExists"
      variable = "s3:prefix"
      values   = concat(local.config.state_keys, local.plan_lock_keys)
    }
  }
}

resource "aws_iam_role_policy" "state_access" {
  for_each = local.roles

  name   = each.value.policy_name
  role   = aws_iam_role.this[each.key].id
  policy = data.aws_iam_policy_document.state_access[each.key].json
}

# Caller-supplied extra inline policies (ADR-0004). Keys are
# "<kind>/<policy name>", so a name may repeat across kinds. The address is
# part of state: renaming a policy replaces the IAM object.
locals {
  extra_policies = merge(
    { for name, doc in var.extra_plan_policies : "plan/${name}" => { kind = "plan", name = name, policy = doc } },
    { for name, doc in var.extra_apply_policies : "apply/${name}" => { kind = "apply", name = name, policy = doc } },
  )
}

resource "aws_iam_role_policy" "extra" {
  for_each = local.extra_policies

  name   = each.value.name
  role   = aws_iam_role.this[each.value.kind].id
  policy = each.value.policy
}
