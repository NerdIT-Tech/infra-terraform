# Offline tests: plan-only, with a provider that never contacts AWS. The
# aws_iam_policy_document data sources are computed locally, so their JSON is
# known at plan time and can be compared exactly.
#
# The infra_terraform_* fixtures were rendered from the hand-rolled policy
# documents that trust-root.tf contained before it used this module, so the first
# run below proves the module reproduces infra-terraform's own role pair
# byte-for-byte (no IAM change on migration).

provider "aws" {
  region                      = "us-east-1"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

variables {
  github_owner      = "NerdIT-Tech"
  oidc_provider_arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
  state_bucket_arn  = "arn:aws:s3:::state-bucket"
}

run "infra_terraform_own_pair_matches_legacy_policies" {
  command = plan

  variables {
    config = {
      repo_name         = "infra-terraform"
      state_keys        = ["terraform.tfstate"]
      plan_refs         = ["main"]
      apply_refs        = []
      plan_environment  = null
      apply_environment = "production"
    }
  }

  assert {
    condition     = aws_iam_role.this["plan"].name == "infra-terraform-plan" && aws_iam_role.this["apply"].name == "infra-terraform-apply"
    error_message = "Role names must stay infra-terraform-plan / infra-terraform-apply."
  }
  assert {
    condition     = jsondecode(data.aws_iam_policy_document.trust["plan"].json) == jsondecode(file("${path.module}/tests/fixtures/infra_terraform_plan_trust.json"))
    error_message = "Plan trust policy differs from the legacy hand-rolled one."
  }
  assert {
    condition     = jsondecode(data.aws_iam_policy_document.trust["apply"].json) == jsondecode(file("${path.module}/tests/fixtures/infra_terraform_apply_trust.json"))
    error_message = "Apply trust policy differs from the legacy hand-rolled one."
  }
  assert {
    condition     = jsondecode(aws_iam_role_policy.state_access["plan"].policy) == jsondecode(file("${path.module}/tests/fixtures/infra_terraform_plan_state.json")) && aws_iam_role_policy.state_access["plan"].name == "terraform-state-read"
    error_message = "Plan state-access policy differs from the legacy one."
  }
  assert {
    condition     = jsondecode(aws_iam_role_policy.state_access["apply"].policy) == jsondecode(file("${path.module}/tests/fixtures/infra_terraform_apply_state.json")) && aws_iam_role_policy.state_access["apply"].name == "terraform-state-read-write"
    error_message = "Apply state-access policy differs from the legacy one."
  }
}

run "plan_environment_adds_pattern_alongside_pull_request" {
  command = plan

  variables {
    config = {
      repo_name        = "demo"
      state_keys       = ["demo/terraform.tfstate"]
      plan_environment = "staging"
    }
  }

  assert {
    condition = jsondecode(data.aws_iam_policy_document.trust["plan"].json).Statement[0].Condition.StringLike["token.actions.githubusercontent.com:sub"] == [
      "repo:NerdIT-Tech@*/demo@*:pull_request",
      "repo:NerdIT-Tech@*/demo@*:ref:refs/heads/main",
      "repo:NerdIT-Tech@*/demo@*:environment:staging",
    ]
    error_message = "Plan trust must keep pull_request/ref shapes and add the environment shape."
  }
}

run "apply_is_environment_only_by_default_and_state_is_scoped" {
  command = plan

  variables {
    config = {
      repo_name  = "demo"
      state_keys = ["a/terraform.tfstate", "b/terraform.tfstate"]
    }
  }

  assert {
    condition     = jsondecode(data.aws_iam_policy_document.trust["apply"].json).Statement[0].Condition.StringLike["token.actions.githubusercontent.com:sub"] == "repo:NerdIT-Tech@*/demo@*:environment:production"
    error_message = "Apply trust must be environment-only unless apply_refs is set."
  }
  assert {
    condition     = toset(jsondecode(aws_iam_role_policy.state_access["apply"].policy).Statement[2].Resource) == toset(["arn:aws:s3:::state-bucket/a/terraform.tfstate.tflock", "arn:aws:s3:::state-bucket/b/terraform.tfstate.tflock"])
    error_message = "Lockfile grants must cover each state key's .tflock object only."
  }
}

run "role_and_policy_names_are_unchanged" {
  command = plan

  variables {
    config = {
      repo_name  = "demo"
      state_keys = ["demo/terraform.tfstate"]
    }
  }

  assert {
    condition     = aws_iam_role.this["plan"].name == "demo-plan" && aws_iam_role.this["apply"].name == "demo-apply"
    error_message = "Role names must stay <repo>-plan / <repo>-apply (renaming replaces the role)."
  }
  assert {
    condition     = aws_iam_role_policy.state_access["plan"].name == "terraform-state-read" && aws_iam_role_policy.state_access["apply"].name == "terraform-state-read-write"
    error_message = "Inline policy names must stay terraform-state-read / terraform-state-read-write."
  }
  assert {
    condition     = output.plan_role_name == "demo-plan" && output.apply_role_name == "demo-apply"
    error_message = "plan_role_name / apply_role_name outputs must keep their values."
  }
  assert {
    condition     = [for s in jsondecode(aws_iam_role_policy.state_access["plan"].policy).Statement : s.Sid] == ["StateBucketList", "StateObjectRead", "StateLockFile", "PlanLockFile", "PlanLockExistenceCheck"] && [for s in jsondecode(aws_iam_role_policy.state_access["apply"].policy).Statement : s.Sid] == ["StateBucketList", "StateObjectReadWrite", "StateLockFile", "PlanLockFile", "PlanLockExistenceCheck"]
    error_message = "State-access statement sids and order must be preserved (plan-lock statements appended, ADR-0010)."
  }
}

run "plan_lock_object_is_granted_to_both_roles_per_state_key" {
  command = plan

  variables {
    config = {
      repo_name  = "demo"
      state_keys = ["a/terraform.tfstate", "b/terraform.tfstate"]
    }
  }

  assert {
    condition     = toset([for s in jsondecode(aws_iam_role_policy.state_access["plan"].policy).Statement : s if s.Sid == "PlanLockFile"][0].Resource) == toset(["arn:aws:s3:::state-bucket/a/terraform.tfstate.planlock", "arn:aws:s3:::state-bucket/b/terraform.tfstate.planlock"])
    error_message = "Plan role must reach each state key's .planlock object (ADR-0010)."
  }
  assert {
    condition     = toset([for s in jsondecode(aws_iam_role_policy.state_access["apply"].policy).Statement : s if s.Sid == "PlanLockFile"][0].Resource) == toset(["arn:aws:s3:::state-bucket/a/terraform.tfstate.planlock", "arn:aws:s3:::state-bucket/b/terraform.tfstate.planlock"])
    error_message = "Apply role must reach each state key's .planlock object to release it (ADR-0010)."
  }
}

run "plan_lock_existence_check_is_if_exists_on_exactly_the_state_and_planlock_prefixes" {
  command = plan

  variables {
    config = {
      repo_name  = "demo"
      state_keys = ["a/terraform.tfstate"]
    }
  }

  assert {
    condition = alltrue([
      for r in ["plan", "apply"] :
      [for s in jsondecode(aws_iam_role_policy.state_access[r].policy).Statement : s if s.Sid == "PlanLockExistenceCheck"][0].Condition.StringEqualsIfExists["s3:prefix"] == ["a/terraform.tfstate", "a/terraform.tfstate.planlock"]
    ])
    error_message = "ListBucket for the plan-lock existence check must be IfExists on exactly the state and planlock keys (ADR-0010)."
  }
}

run "extra_policies_attach_with_given_names_and_json" {
  command = plan

  variables {
    config = {
      repo_name  = "demo"
      state_keys = ["demo/terraform.tfstate"]
    }
    extra_plan_policies = {
      "read-other" = "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Sid\":\"P\",\"Effect\":\"Allow\",\"Action\":\"iam:GetRole\",\"Resource\":\"*\"}]}"
      "shared"     = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
    extra_apply_policies = {
      "manage-other" = "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Sid\":\"A\",\"Effect\":\"Deny\",\"Action\":\"iam:DeleteRole\",\"Resource\":\"*\"}]}"
      "shared"       = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  assert {
    condition     = toset(keys(aws_iam_role_policy.extra)) == toset(["plan/read-other", "plan/shared", "apply/manage-other", "apply/shared"])
    error_message = "Extra policies must be keyed <kind>/<name>, one per kind even when names repeat."
  }
  assert {
    condition     = aws_iam_role_policy.extra["plan/read-other"].name == "read-other" && aws_iam_role_policy.extra["apply/manage-other"].name == "manage-other"
    error_message = "Extra policies must keep the given names."
  }
  assert {
    condition     = jsondecode(aws_iam_role_policy.extra["apply/manage-other"].policy).Statement[0].Sid == "A" && jsondecode(aws_iam_role_policy.extra["plan/read-other"].policy).Statement[0].Action == "iam:GetRole"
    error_message = "Extra policy JSON must be attached as given."
  }
  assert {
    condition     = aws_iam_role_policy.state_access["plan"].name == "terraform-state-read"
    error_message = "State-access policies must be unaffected by extra policies."
  }
}

run "no_extra_policies_by_default" {
  command = plan

  variables {
    config = {
      repo_name  = "demo"
      state_keys = ["demo/terraform.tfstate"]
    }
  }

  assert {
    condition     = length(aws_iam_role_policy.extra) == 0
    error_message = "Without extra_*_policies no extra policy may exist (ci_roles must see no change)."
  }
}

run "role_name_globs_follow_the_naming_convention" {
  command = plan

  variables {
    config = {
      repo_name  = "demo"
      state_keys = ["demo/terraform.tfstate"]
    }
  }

  assert {
    condition     = output.role_name_globs == ["*-plan", "*-apply"]
    error_message = "role_name_globs must be plan then apply (policy JSON order depends on it)."
  }
  assert {
    condition     = alltrue([for i, k in ["plan", "apply"] : endswith(aws_iam_role.this[k].name, trimprefix(output.role_name_globs[i], "*"))])
    error_message = "Every real role name must match its glob."
  }
}
