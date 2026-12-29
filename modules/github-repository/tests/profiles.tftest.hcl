# Offline tests (mock provider, plan only) pinning what each profile resolves
# to -- the policy that lives here, not in repositories.tf. Run with
# `tofu -chdir=modules/github-repository test`.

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
      github_repository.this.delete_branch_on_merge == true &&
      github_repository.this.squash_merge_commit_title == "COMMIT_OR_PR_TITLE"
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
      github_repository.this.delete_branch_on_merge == false &&
      github_repository.this.squash_merge_commit_title == "COMMIT_OR_PR_TITLE"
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
      github_repository.this.delete_branch_on_merge == true &&
      github_repository.this.squash_merge_commit_title == "COMMIT_OR_PR_TITLE"
    )
    error_message = "terraform_iac profile repository settings changed"
  }

  assert {
    condition = (
      length(github_repository_ruleset.default) == 1 &&
      github_repository_ruleset.default[0].rules[0].pull_request[0].required_approving_review_count == 0 &&
      toset([for c in github_repository_ruleset.default[0].rules[0].required_status_checks[0].required_check : c.context]) == toset(["Plan", "Lint PR title / Lint PR title"])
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

# Status check settings (ADR-0005). Each profile requires an up-to-date branch
# and accepts a check from any app. The runs turn on protection because
# adopted_legacy has none, and set checks because only terraform_iac has any.
run "status_checks_strict_from_any_app_by_default_standard" {
  command = plan

  variables {
    profile = "standard"
    policy = {
      enable_branch_protection = true
      required_status_checks   = ["Plan", "Lint"]
    }
  }

  assert {
    condition = (
      github_repository_ruleset.default[0].rules[0].required_status_checks[0].strict_required_status_checks_policy == true &&
      length(github_repository_ruleset.default[0].rules[0].required_status_checks[0].required_check) == 2 &&
      alltrue([for c in github_repository_ruleset.default[0].rules[0].required_status_checks[0].required_check : c.integration_id == null])
    )
    error_message = "standard must require up-to-date branches and accept a check from any app by default"
  }
}

run "status_checks_strict_from_any_app_by_default_adopted_legacy" {
  command = plan

  variables {
    profile = "adopted_legacy"
    policy = {
      enable_branch_protection = true
      required_status_checks   = ["Plan", "Lint"]
    }
  }

  assert {
    condition = (
      github_repository_ruleset.default[0].rules[0].required_status_checks[0].strict_required_status_checks_policy == true &&
      length(github_repository_ruleset.default[0].rules[0].required_status_checks[0].required_check) == 2 &&
      alltrue([for c in github_repository_ruleset.default[0].rules[0].required_status_checks[0].required_check : c.integration_id == null])
    )
    error_message = "adopted_legacy must require up-to-date branches and accept a check from any app by default"
  }
}

run "status_checks_strict_from_any_app_by_default_terraform_iac" {
  command = plan

  variables {
    profile = "terraform_iac"
    policy = {
      enable_branch_protection = true
      required_status_checks   = ["Plan", "Lint"]
    }
  }

  assert {
    condition = (
      github_repository_ruleset.default[0].rules[0].required_status_checks[0].strict_required_status_checks_policy == true &&
      length(github_repository_ruleset.default[0].rules[0].required_status_checks[0].required_check) == 2 &&
      alltrue([for c in github_repository_ruleset.default[0].rules[0].required_status_checks[0].required_check : c.integration_id == null])
    )
    error_message = "terraform_iac must require up-to-date branches and accept a check from any app by default"
  }
}

run "strict_status_checks_can_be_turned_off" {
  command = plan

  variables {
    policy = {
      required_status_checks        = ["Plan"]
      strict_required_status_checks = false
    }
  }

  assert {
    condition     = github_repository_ruleset.default[0].rules[0].required_status_checks[0].strict_required_status_checks_policy == false
    error_message = "policy.strict_required_status_checks = false must turn off the up-to-date requirement"
  }
}

# 15368 is the GitHub Actions app.
run "integration_id_applies_to_every_required_check" {
  command = plan

  variables {
    policy = {
      required_status_checks                = ["Plan", "Lint"]
      required_status_checks_integration_id = 15368
    }
  }

  assert {
    condition = (
      length(github_repository_ruleset.default[0].rules[0].required_status_checks[0].required_check) == 2 &&
      alltrue([for c in github_repository_ruleset.default[0].rules[0].required_status_checks[0].required_check : c.integration_id == 15368]) &&
      github_repository_ruleset.default[0].rules[0].required_status_checks[0].strict_required_status_checks_policy == true
    )
    error_message = "policy.required_status_checks_integration_id must apply to every required check and leave strict on"
  }
}

# The provider treats 0 as unset, which would accept a check from any app.
run "zero_integration_id_rejected" {
  command = plan

  variables {
    policy = { required_status_checks_integration_id = 0 }
  }

  expect_failures = [var.policy]
}

# Squash title (ADR-0009). COMMIT_OR_PR_TITLE is GitHub's default: a pull
# request with one commit uses that commit's message, which nothing lints.
run "squash_title_can_be_the_pr_title" {
  command = plan

  variables {
    policy = { squash_merge_commit_title = "PR_TITLE" }
  }

  assert {
    condition     = github_repository.this.squash_merge_commit_title == "PR_TITLE"
    error_message = "policy.squash_merge_commit_title must reach the repository"
  }
}

run "invalid_squash_title_rejected" {
  command = plan

  variables {
    policy = { squash_merge_commit_title = "PR_BODY" }
  }

  expect_failures = [var.policy]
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

# The `name` output is what other root files reference instead of repeating
# the repository name as a string, so a typo fails the plan.
# GitHub stores no actor_id for OrganizationAdmin, so the provider reads it
# back as 0. A different value here shows a change on every plan.
run "org_admin_bypass_actor_id_matches_what_github_returns" {
  command = plan

  assert {
    condition = (
      length(github_repository_ruleset.default[0].bypass_actors) == 1 &&
      github_repository_ruleset.default[0].bypass_actors[0].actor_type == "OrganizationAdmin" &&
      github_repository_ruleset.default[0].bypass_actors[0].actor_id == 0 &&
      github_repository_ruleset.default[0].bypass_actors[0].bypass_mode == "always"
    )
    error_message = "the OrganizationAdmin bypass actor must use actor_id 0, or every plan shows a change"
  }
}

run "name_output_matches_input" {
  command = plan

  assert {
    condition     = output.name == "t"
    error_message = "the name output must equal var.name"
  }
}

# CI role pair (ADR-0005). tf-iams is exercised offline with a mocked aws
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

# Ruleset details (ADR-0005): protects the default branch, active, blocks
# deletion and force-push, lets org admins bypass unless enforce_admins.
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
    enforce_admins = true
  }

  assert {
    condition     = length(github_repository_ruleset.default[0].bypass_actors) == 0
    error_message = "enforce_admins = true must leave the ruleset with no bypass actors"
  }
}

# Required checks that nobody can bypass (ADR-0008). A bypass covers a whole
# ruleset, so the option moves the checks into a second ruleset without one.
run "required_checks_share_the_bypassable_ruleset_by_default" {
  command = plan

  variables {
    policy = {
      required_status_checks = ["Plan", "Lint"]
    }
  }

  assert {
    condition = (
      length(github_repository_ruleset.required_checks) == 0 &&
      length(github_repository_ruleset.default) == 1 &&
      toset([for c in github_repository_ruleset.default[0].rules[0].required_status_checks[0].required_check : c.context]) == toset(["Plan", "Lint"]) &&
      length(github_repository_ruleset.default[0].bypass_actors) == 1
    )
    error_message = "by default, one ruleset must hold the required checks and keep the admin bypass"
  }
}

run "no_bypass_moves_required_checks_to_their_own_ruleset" {
  command = plan

  variables {
    policy = {
      required_status_checks           = ["Plan", "Lint"]
      required_status_checks_no_bypass = true
    }
  }

  assert {
    condition = (
      length(github_repository_ruleset.required_checks) == 1 &&
      github_repository_ruleset.required_checks[0].name == "main required checks" &&
      github_repository_ruleset.required_checks[0].target == "branch" &&
      github_repository_ruleset.required_checks[0].enforcement == "active" &&
      github_repository_ruleset.required_checks[0].conditions[0].ref_name[0].include == tolist(["~DEFAULT_BRANCH"]) &&
      length(github_repository_ruleset.required_checks[0].bypass_actors) == 0
    )
    error_message = "the option must plan an active ruleset on the default branch that nobody can bypass"
  }

  assert {
    condition = (
      toset([for c in github_repository_ruleset.required_checks[0].rules[0].required_status_checks[0].required_check : c.context]) == toset(["Plan", "Lint"]) &&
      length(github_repository_ruleset.required_checks[0].rules[0].pull_request) == 0 &&
      github_repository_ruleset.required_checks[0].rules[0].deletion != true &&
      github_repository_ruleset.required_checks[0].rules[0].non_fast_forward != true &&
      github_repository_ruleset.required_checks[0].rules[0].required_signatures != true
    )
    error_message = "the no-bypass ruleset must hold exactly the required checks and no other rule"
  }

  assert {
    condition = (
      length(github_repository_ruleset.default) == 1 &&
      github_repository_ruleset.default[0].name == "main" &&
      length(github_repository_ruleset.default[0].rules[0].required_status_checks) == 0 &&
      github_repository_ruleset.default[0].rules[0].pull_request[0].required_approving_review_count == 1 &&
      github_repository_ruleset.default[0].rules[0].deletion == true &&
      github_repository_ruleset.default[0].rules[0].non_fast_forward == true &&
      github_repository_ruleset.default[0].rules[0].required_signatures == true &&
      length(github_repository_ruleset.default[0].bypass_actors) == 1 &&
      github_repository_ruleset.default[0].bypass_actors[0].actor_type == "OrganizationAdmin"
    )
    error_message = "the existing ruleset must hold no checks and keep its other rules, its review rule, and its admin bypass"
  }
}

run "no_bypass_keeps_the_strict_flag_and_integration_id" {
  command = plan

  variables {
    policy = {
      required_status_checks                = ["Plan", "Lint"]
      required_status_checks_no_bypass      = true
      strict_required_status_checks         = false
      required_status_checks_integration_id = 15368
    }
  }

  assert {
    condition = (
      github_repository_ruleset.required_checks[0].rules[0].required_status_checks[0].strict_required_status_checks_policy == false &&
      length(github_repository_ruleset.required_checks[0].rules[0].required_status_checks[0].required_check) == 2 &&
      alltrue([for c in github_repository_ruleset.required_checks[0].rules[0].required_status_checks[0].required_check : c.integration_id == 15368])
    )
    error_message = "the strict flag and the integration ID must follow the checks into the no-bypass ruleset"
  }
}

run "no_bypass_requires_an_up_to_date_branch_by_default" {
  command = plan

  variables {
    policy = {
      required_status_checks           = ["Plan"]
      required_status_checks_no_bypass = true
    }
  }

  assert {
    condition     = github_repository_ruleset.required_checks[0].rules[0].required_status_checks[0].strict_required_status_checks_policy == true
    error_message = "the profile's strict flag must follow the checks into the no-bypass ruleset"
  }
}

run "no_bypass_with_enforce_admins_leaves_no_bypass_anywhere" {
  command = plan

  variables {
    enforce_admins = true
    policy = {
      required_status_checks           = ["Plan"]
      required_status_checks_no_bypass = true
    }
  }

  assert {
    condition = (
      length(github_repository_ruleset.default) == 1 &&
      length(github_repository_ruleset.default[0].bypass_actors) == 0 &&
      length(github_repository_ruleset.required_checks) == 1 &&
      length(github_repository_ruleset.required_checks[0].bypass_actors) == 0
    )
    error_message = "with enforce_admins and the option both on, neither ruleset may have a bypass actor"
  }
}

run "no_bypass_needs_required_checks" {
  command = plan

  variables {
    policy = { required_status_checks_no_bypass = true }
  }

  expect_failures = [github_repository.this]
}

run "no_bypass_needs_branch_protection" {
  command = plan

  variables {
    policy = {
      enable_branch_protection         = false
      required_status_checks           = ["Plan"]
      required_status_checks_no_bypass = true
    }
  }

  expect_failures = [github_repository.this]
}

# Environments and variables (ADR-0005) default to none.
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
    error_message = "repositories must archive, not delete, when destroyed (ADR-0006)"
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


# The root's module "repository" passes null for every argument a repository
# entry omits (repositories.tf). A null must plan the same as an omitted
# argument, which `nullable = false` on each defaulted variable guarantees.
run "null_arguments_use_defaults" {
  command = plan

  variables {
    profile                    = null
    description                = null
    topics                     = null
    has_issues                 = null
    enable_pages               = null
    pages_source               = null
    vulnerability_alerts       = null
    default_branch             = null
    require_code_owner_reviews = null
    enforce_admins             = null
    require_signed_commits     = null
    policy                     = null
    environments               = null
    actions_variables          = null
    homepage_url               = null
    gitignore_template         = null
    license_template           = null
    ci                         = null
  }

  assert {
    condition = (
      github_repository.this.description == "" &&
      length(github_repository.this.topics) == 0 &&
      github_repository.this.has_issues == true &&
      github_repository.this.auto_init == true &&
      github_repository.this.allow_merge_commit == false &&
      github_repository.this.delete_branch_on_merge == true
    )
    error_message = "a null argument must plan like the module default (standard profile)"
  }

  assert {
    condition = (
      length(github_repository_vulnerability_alerts.this) == 1 &&
      length(github_repository_pages.this) == 0 &&
      length(github_repository_ruleset.default) == 1 &&
      github_repository_ruleset.default[0].name == "main" &&
      length(github_repository_ruleset.default[0].bypass_actors) == 1 &&
      github_repository_ruleset.default[0].rules[0].required_signatures == true &&
      github_repository_ruleset.default[0].rules[0].pull_request[0].require_code_owner_review == false &&
      github_repository_ruleset.default[0].rules[0].pull_request[0].required_approving_review_count == 1
    )
    error_message = "a null argument must plan like the module default (alerts, pages, ruleset)"
  }

  assert {
    condition = (
      length(github_repository_environment.this) == 0 &&
      length(github_actions_variable.this) == 0 &&
      length(module.ci) == 0
    )
    error_message = "null environments, actions_variables, and ci must create nothing"
  }
}

run "pages_builds_from_a_workflow_by_default" {
  command = plan

  variables {
    enable_pages = true
  }

  assert {
    condition = (
      github_repository_pages.this[0].build_type == "workflow" &&
      length(github_repository_pages.this[0].source) == 0
    )
    error_message = "enable_pages alone must plan a workflow-built site with no branch source"
  }
}

run "pages_publishes_from_a_branch" {
  command = plan

  variables {
    enable_pages = true
    pages_source = { branch = "gh-pages" }
  }

  assert {
    condition = (
      github_repository_pages.this[0].build_type == "legacy" &&
      github_repository_pages.this[0].source[0].branch == "gh-pages" &&
      github_repository_pages.this[0].source[0].path == "/"
    )
    error_message = "pages_source must plan a branch-published site, from the root path by default"
  }
}

run "pages_source_needs_pages_enabled" {
  command = plan

  variables {
    pages_source = { branch = "gh-pages" }
  }

  expect_failures = [var.pages_source]
}
