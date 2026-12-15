# Offline tests (mock provider, plan only) pinning what each profile resolves
# to -- the policy ADR-0029 moved out of repositories.tf. Run with
# `terraform -chdir=modules/github-repository test`.

mock_provider "github" {}

variables {
  name       = "t"
  visibility = "public"
}

run "standard_is_default" {
  command = plan

  assert {
    condition = (
      github_repository.this.auto_init == true &&
      github_repository.this.has_wiki == false &&
      github_repository.this.has_projects == false &&
      github_repository.this.allow_squash_merge == true &&
      github_repository.this.allow_merge_commit == false &&
      github_repository.this.allow_rebase_merge == false &&
      github_repository.this.delete_branch_on_merge == true
    )
    error_message = "standard profile repository settings changed"
  }

  assert {
    condition = (
      length(github_repository_ruleset.default) == 1 &&
      github_repository_ruleset.default[0].rules[0].pull_request[0].required_approving_review_count == 1 &&
      length(github_repository_ruleset.default[0].rules[0].required_status_checks) == 0
    )
    error_message = "standard profile default-branch ruleset changed"
  }
}

run "adopted_legacy" {
  command = plan

  variables {
    profile = "adopted_legacy"
  }

  assert {
    condition = (
      github_repository.this.auto_init == false &&
      github_repository.this.has_wiki == true &&
      github_repository.this.has_projects == true &&
      github_repository.this.allow_squash_merge == true &&
      github_repository.this.allow_merge_commit == true &&
      github_repository.this.allow_rebase_merge == true &&
      github_repository.this.delete_branch_on_merge == false
    )
    error_message = "adopted_legacy profile repository settings changed"
  }

  assert {
    condition     = length(github_repository_ruleset.default) == 0
    error_message = "adopted_legacy must not enable default-branch ruleset"
  }
}

run "terraform_iac" {
  command = plan

  variables {
    profile = "terraform_iac"
  }

  assert {
    condition = (
      github_repository.this.auto_init == false &&
      github_repository.this.allow_squash_merge == true &&
      github_repository.this.allow_merge_commit == false &&
      github_repository.this.allow_rebase_merge == false &&
      github_repository.this.delete_branch_on_merge == true
    )
    error_message = "terraform_iac profile repository settings changed"
  }

  assert {
    condition = (
      length(github_repository_ruleset.default) == 1 &&
      github_repository_ruleset.default[0].rules[0].pull_request[0].required_approving_review_count == 0 &&
      toset([for c in github_repository_ruleset.default[0].rules[0].required_status_checks[0].required_check : c.context]) == toset(["Plan", "Lint PR title"])
    )
    error_message = "terraform_iac default-branch ruleset changed"
  }
}

# gitops: adopted_legacy with a few settings trimmed.
run "overrides_beat_profile" {
  command = plan

  variables {
    profile = "adopted_legacy"
    policy = {
      has_wiki               = false
      allow_rebase_merge     = false
      delete_branch_on_merge = true
    }
  }

  assert {
    condition = (
      github_repository.this.has_wiki == false &&
      github_repository.this.allow_rebase_merge == false &&
      github_repository.this.delete_branch_on_merge == true &&
      github_repository.this.has_projects == true &&
      github_repository.this.allow_merge_commit == true
    )
    error_message = "explicit arguments must override the profile; the rest must follow it"
  }
}

# homeassistant-iac: terraform_iac with extra settings.
run "override_on_terraform_iac" {
  command = plan

  variables {
    profile = "terraform_iac"
    policy = {
      has_projects       = true
      allow_merge_commit = true
    }
  }

  assert {
    condition = (
      github_repository.this.has_projects == true &&
      github_repository.this.allow_merge_commit == true &&
      length(github_repository_ruleset.default) == 1
    )
    error_message = "override on terraform_iac mis-resolved"
  }
}

run "override_can_disable_protection" {
  command = plan

  variables {
    policy = {
      enable_branch_protection = false
    }
  }

  assert {
    condition     = length(github_repository_ruleset.default) == 0
    error_message = "enable_branch_protection = false must beat the standard profile"
  }
}

# A null attribute inside policy is "not set": the profile value wins.
run "null_policy_attribute_uses_profile" {
  command = plan

  variables {
    profile = "adopted_legacy"
    policy = {
      has_wiki           = null
      allow_merge_commit = false
    }
  }

  assert {
    condition = (
      github_repository.this.has_wiki == true &&
      github_repository.this.allow_merge_commit == false
    )
    error_message = "null policy attribute must fall back to the profile; a set one must still override"
  }
}

run "policy_review_count_and_checks_override" {
  command = plan

  variables {
    policy = {
      required_approving_review_count = 0
      required_status_checks          = ["Plan"]
    }
  }

  assert {
    condition = (
      github_repository_ruleset.default[0].rules[0].pull_request[0].required_approving_review_count == 0 &&
      toset([for c in github_repository_ruleset.default[0].rules[0].required_status_checks[0].required_check : c.context]) == toset(["Plan"])
    )
    error_message = "policy review count / status checks must override the profile"
  }
}

run "unknown_profile_rejected" {
  command = plan

  variables {
    profile = "bogus"
  }

  expect_failures = [var.profile]
}

run "template_requires_auto_init" {
  command = plan

  variables {
    profile            = "adopted_legacy"
    gitignore_template = "Go"
  }

  expect_failures = [github_repository.this]
}

# ADR-0030: the `name` output is what other root files reference instead of
# repeating the repository name as a string.
run "name_output_matches_input" {
  command = plan

  assert {
    condition     = output.name == "t"
    error_message = "the name output must equal var.name"
  }
}

# CI role pair (ADR-0042). tf-iams is exercised offline with a mocked aws
# provider; the policy-document mock returns valid JSON for aws_iam_role.
mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

run "ci_unset_creates_no_roles" {
  command = plan

  assert {
    condition     = length(module.ci) == 0 && output.ci_role_arns == null
    error_message = "without ci the module must create no role pair and output null"
  }
}

run "ci_set_creates_role_pair_for_own_name" {
  command = plan

  variables {
    ci = {
      github_owner      = "NerdIT-Tech"
      oidc_provider_arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
      state_bucket_arn  = "arn:aws:s3:::state-bucket"
      config = {
        state_keys        = ["t/terraform.tfstate"]
        plan_environment  = "homelab"
        apply_environment = "homelab"
      }
    }
  }

  assert {
    condition     = length(module.ci) == 1
    error_message = "ci set must create exactly one role pair"
  }

  assert {
    condition     = module.ci[0].plan_role_name == "t-plan" && module.ci[0].apply_role_name == "t-apply"
    error_message = "role names must derive from the module's own name"
  }
}

run "ci_config_must_not_set_repo_name" {
  command = plan

  variables {
    ci = {
      github_owner      = "NerdIT-Tech"
      oidc_provider_arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
      state_bucket_arn  = "arn:aws:s3:::state-bucket"
      config            = { repo_name = "other", state_keys = ["x"] }
    }
  }

  expect_failures = [var.ci]
}

# Ruleset details (ADR-0045): protects the default branch, active, blocks
# deletion and force-push, lets org admins bypass unless policy.enforce_admins.
run "ruleset_protects_default_branch" {
  command = plan

  assert {
    condition = (
      github_repository_ruleset.default[0].target == "branch" &&
      github_repository_ruleset.default[0].enforcement == "active" &&
      github_repository_ruleset.default[0].rules[0].deletion == true &&
      github_repository_ruleset.default[0].rules[0].non_fast_forward == true &&
      length(github_repository_ruleset.default[0].bypass_actors) == 1
    )
    error_message = "ruleset must be active, block deletion and force-push, and let org admins bypass by default"
  }
}

run "enforce_admins_removes_bypass" {
  command = plan

  variables {
    policy = { enforce_admins = true }
  }

  assert {
    condition     = length(github_repository_ruleset.default[0].bypass_actors) == 0
    error_message = "enforce_admins = true must leave the ruleset with no bypass actors"
  }
}

# Environments and variables (ADR-0045) default to none.
run "environments_and_variables_default_to_none" {
  command = plan

  assert {
    condition     = length(github_repository_environment.this) == 0 && length(github_actions_variable.this) == 0
    error_message = "no environments or variables unless the caller supplies them"
  }
}

run "environments_created_from_input" {
  command = plan

  variables {
    environments = {
      production = {}
      github-pages = {
        deployment_branches = { patterns = ["main", "gh-pages"] }
      }
      approved = {
        prevent_self_review = true
        reviewer_users      = [64753032]
        deployment_branches = { protected_branches = true }
      }
    }
  }

  assert {
    condition = (
      toset(keys(github_repository_environment.this)) == toset(["production", "github-pages", "approved"]) &&
      length(github_repository_environment.this["production"].deployment_branch_policy) == 0 &&
      github_repository_environment.this["github-pages"].deployment_branch_policy[0].custom_branch_policies == true &&
      github_repository_environment.this["approved"].deployment_branch_policy[0].protected_branches == true &&
      github_repository_environment.this["approved"].prevent_self_review == true &&
      length(github_repository_environment.this["approved"].reviewers) == 1
    )
    error_message = "environments must be created from the map with their reviewers and branch policy"
  }

  assert {
    condition     = toset(keys(github_repository_environment_deployment_policy.this)) == toset(["github-pages/main", "github-pages/gh-pages"])
    error_message = "one deployment policy per custom branch pattern"
  }
}

run "environment_needs_exactly_one_branch_rule" {
  command = plan

  variables {
    environments = {
      bad = { deployment_branches = {} }
    }
  }

  expect_failures = [var.environments]
}

run "actions_variables_created_from_input" {
  command = plan

  variables {
    actions_variables = { AWS_REGION = "us-east-1" }
  }

  assert {
    condition     = github_actions_variable.this["AWS_REGION"].value == "us-east-1" && length(github_actions_variable.this) == 1
    error_message = "actions_variables must become repository variables"
  }
}

run "invalid_variable_name_rejected" {
  command = plan

  variables {
    actions_variables = { "1BAD" = "x" }
  }

  expect_failures = [var.actions_variables]
}

run "role_arn_variables_derived_from_ci" {
  command = plan

  variables {
    actions_variables = { AWS_REGION = "us-east-1" }
    ci = {
      github_owner      = "NerdIT-Tech"
      oidc_provider_arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
      state_bucket_arn  = "arn:aws:s3:::state-bucket"
      config            = { state_keys = ["t/terraform.tfstate"] }
    }
  }

  assert {
    condition     = toset(keys(github_actions_variable.this)) == toset(["AWS_REGION", "TF_AWS_PLAN_ROLE_ARN", "TF_AWS_APPLY_ROLE_ARN"])
    error_message = "role ARN variables must be created alongside the user's, from the ci role pair"
  }
}

run "role_arn_variable_collision_rejected" {
  command = plan

  variables {
    actions_variables = { TF_AWS_PLAN_ROLE_ARN = "arn:aws:iam::1:role/x" }
    ci = {
      github_owner      = "NerdIT-Tech"
      oidc_provider_arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
      state_bucket_arn  = "arn:aws:s3:::state-bucket"
      config            = { state_keys = ["t/terraform.tfstate"] }
    }
  }

  expect_failures = [var.actions_variables]
}

run "archives_instead_of_deleting" {
  command = plan

  assert {
    condition     = github_repository.this.archive_on_destroy == true
    error_message = "repositories must archive, not delete, when destroyed (ADR-0046)"
  }
}

run "auto_merge_off_by_default_and_overridable" {
  command = plan

  assert {
    condition     = github_repository.this.allow_auto_merge == false
    error_message = "allow_auto_merge must default to false in the standard profile"
  }
}

run "auto_merge_policy_override" {
  command = plan

  variables {
    policy = { allow_auto_merge = true }
  }

  assert {
    condition     = github_repository.this.allow_auto_merge == true
    error_message = "policy.allow_auto_merge did not override the profile"
  }
}


# ADR-0049: has_issues, vulnerability_alerts and the three ruleset knobs moved
# from top-level variables into the profiles. Each profile must resolve them
# to the old variable defaults.
run "moved_knobs_standard" {
  command = plan

  assert {
    condition = (
      github_repository.this.has_issues == true &&
      length(github_repository_vulnerability_alerts.this) == 1 &&
      github_repository_ruleset.default[0].rules[0].pull_request[0].require_code_owner_review == false &&
      github_repository_ruleset.default[0].rules[0].required_signatures == true &&
      length(github_repository_ruleset.default[0].bypass_actors) == 1
    )
    error_message = "standard profile must keep has_issues, vulnerability alerts, no code-owner review, signed commits and the admin bypass"
  }
}

run "moved_knobs_adopted_legacy" {
  command = plan

  variables {
    profile = "adopted_legacy"
  }

  assert {
    condition = (
      github_repository.this.has_issues == true &&
      length(github_repository_vulnerability_alerts.this) == 1 &&
      local.effective.require_code_owner_reviews == false &&
      local.effective.require_signed_commits == true &&
      local.effective.enforce_admins == false
    )
    error_message = "adopted_legacy profile must keep has_issues, vulnerability alerts and the old ruleset knob defaults"
  }
}

run "moved_knobs_adopted_legacy_with_protection" {
  command = plan

  variables {
    profile = "adopted_legacy"
    policy  = { enable_branch_protection = true }
  }

  assert {
    condition = (
      github_repository_ruleset.default[0].rules[0].pull_request[0].require_code_owner_review == false &&
      github_repository_ruleset.default[0].rules[0].required_signatures == true &&
      length(github_repository_ruleset.default[0].bypass_actors) == 1
    )
    error_message = "adopted_legacy with protection turned on must use the old ruleset knob defaults"
  }
}

run "moved_knobs_terraform_iac" {
  command = plan

  variables {
    profile = "terraform_iac"
  }

  assert {
    condition = (
      github_repository.this.has_issues == true &&
      length(github_repository_vulnerability_alerts.this) == 1 &&
      github_repository_ruleset.default[0].rules[0].pull_request[0].require_code_owner_review == false &&
      github_repository_ruleset.default[0].rules[0].required_signatures == true &&
      length(github_repository_ruleset.default[0].bypass_actors) == 1
    )
    error_message = "terraform_iac profile must keep has_issues, vulnerability alerts, no code-owner review, signed commits and the admin bypass"
  }
}

run "moved_knobs_overridable" {
  command = plan

  variables {
    policy = {
      has_issues                 = false
      vulnerability_alerts       = false
      require_code_owner_reviews = true
      require_signed_commits     = false
    }
  }

  assert {
    condition = (
      github_repository.this.has_issues == false &&
      length(github_repository_vulnerability_alerts.this) == 0 &&
      github_repository_ruleset.default[0].rules[0].pull_request[0].require_code_owner_review == true &&
      github_repository_ruleset.default[0].rules[0].required_signatures == false
    )
    error_message = "the moved knobs must be overridable through policy"
  }
}

# Every profile must define the same keys: the allowed policy keys are read
# from the standard profile only.
run "profiles_share_one_key_set" {
  command = plan

  assert {
    condition     = alltrue([for p in local.profiles : toset(keys(p)) == toset(local.policy_keys)])
    error_message = "every profile in local.profiles must have the same keys"
  }
}

# ADR-0049: an unknown policy key fails the plan instead of being dropped.
run "unknown_policy_key_rejected" {
  command = plan

  variables {
    policy = { allow_auto_marge = true }
  }

  expect_failures = [var.policy]
}

run "wrong_policy_value_type_rejected" {
  command = plan

  variables {
    policy = { has_wiki = "sometimes" }
  }

  expect_failures = [var.policy]
}

run "review_count_out_of_range_rejected" {
  command = plan

  variables {
    policy = { required_approving_review_count = 7 }
  }

  expect_failures = [var.policy]
}
