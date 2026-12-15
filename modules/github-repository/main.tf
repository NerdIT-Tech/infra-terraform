locals {
  # Policy defaults per repository shape (ADR-0029). Every key is overridable
  # through var.policy (ADR-0034); a null or omitted attribute means "use the
  # profile". The keys and value kinds here are the only list of policy keys:
  # var.policy's validations derive from them (ADR-0049). To add a knob: add
  # the key to each profile below, use local.effective.<key> where it applies,
  # and add a line to var.policy's description. Every profile must have the
  # same keys with values of the same kind (bool, number or list of strings).
  profiles = {
    standard = {
      auto_init                       = true
      has_issues                      = true
      has_wiki                        = false
      has_projects                    = false
      vulnerability_alerts            = true
      allow_squash_merge              = true
      allow_merge_commit              = false
      allow_rebase_merge              = false
      allow_auto_merge                = false
      delete_branch_on_merge          = true
      enable_branch_protection        = true
      required_approving_review_count = 1
      require_code_owner_reviews      = false
      require_signed_commits          = true
      enforce_admins                  = false
      required_status_checks          = []
    }
    adopted_legacy = {
      auto_init                       = false
      has_issues                      = true
      has_wiki                        = true
      has_projects                    = true
      vulnerability_alerts            = true
      allow_squash_merge              = true
      allow_merge_commit              = true
      allow_rebase_merge              = true
      allow_auto_merge                = false
      delete_branch_on_merge          = false
      enable_branch_protection        = false
      required_approving_review_count = 1
      require_code_owner_reviews      = false
      require_signed_commits          = true
      enforce_admins                  = false
      required_status_checks          = []
    }
    # required_status_checks must equal workflow job names; checked offline by
    # .github/scripts/check-required-checks.py (ADR-0039).
    terraform_iac = {
      auto_init                       = false
      has_issues                      = true
      has_wiki                        = false
      has_projects                    = false
      vulnerability_alerts            = true
      allow_squash_merge              = true
      allow_merge_commit              = false
      allow_rebase_merge              = false
      allow_auto_merge                = false
      delete_branch_on_merge          = true
      enable_branch_protection        = true
      required_approving_review_count = 0
      require_code_owner_reviews      = false
      require_signed_commits          = true
      enforce_admins                  = false
      required_status_checks          = ["Plan", "Lint PR title"]
    }
  }

  # Derived from the standard profile; read by var.policy's validations.
  # Kind: a list value means list of strings, a bool means bool, else number.
  policy_keys = sort(keys(local.profiles.standard))
  policy_key_kinds = {
    for k, v in local.profiles.standard :
    k => can(tolist(v)) ? "list" : can(tobool(v)) ? "bool" : "number"
  }

  # Overrides are converted to the profile value's kind, as the old object
  # type did, so "true" or "1" behave exactly as before.
  effective = merge(
    local.profiles[var.profile],
    { for k, v in var.policy : k => tobool(v) if v != null && lookup(local.policy_key_kinds, k, "") == "bool" },
    { for k, v in var.policy : k => tonumber(v) if v != null && lookup(local.policy_key_kinds, k, "") == "number" },
    { for k, v in var.policy : k => [for s in tolist(v) : tostring(s)] if v != null && lookup(local.policy_key_kinds, k, "") == "list" },
  )
}

resource "github_repository" "this" {
  name         = var.name
  description  = var.description
  visibility   = var.visibility
  homepage_url = var.homepage_url
  topics       = var.topics

  has_issues   = local.effective.has_issues
  has_wiki     = local.effective.has_wiki
  has_projects = local.effective.has_projects

  # auto_init ensures the repo has a default branch to protect and seed
  # with the gitignore/license templates below. Set to false when
  # importing a repo that already has content -- auto_init only affects
  # creation, so leaving it true would just create a spurious plan diff.
  auto_init          = local.effective.auto_init
  gitignore_template = var.gitignore_template
  license_template   = var.license_template

  allow_squash_merge     = local.effective.allow_squash_merge
  allow_merge_commit     = local.effective.allow_merge_commit
  allow_rebase_merge     = local.effective.allow_rebase_merge
  allow_auto_merge       = local.effective.allow_auto_merge
  delete_branch_on_merge = local.effective.delete_branch_on_merge

  archive_on_destroy = true

  # Pages is managed via the separate github_repository_pages resource
  # below when enable_pages is set -- ignore_changes here stops this
  # resource's own refresh from fighting that one over the pages block.
  #
  # Two separate guards against losing a repo (ADR-0046, ADR-0023):
  #
  # - prevent_destroy blocks destroying or replacing the resource while this
  #   block exists, e.g. an attribute change that forces a new repo. It does
  #   NOT help when the whole `module` block is removed or renamed: the
  #   lifecycle rule is removed with the configuration, and the plan shows a
  #   plain destroy.
  # - archive_on_destroy turns that destroy into an archive, so the repo and
  #   its history survive. check-no-destroy.py also fails the plan and apply
  #   jobs on any repository delete unless the PR carries `allow-destroy`.
  #
  # Deleting a repo for real: add the label, and drop archive_on_destroy and
  # prevent_destroy in their own reviewed PR first.
  lifecycle {
    ignore_changes  = [pages]
    prevent_destroy = true

    precondition {
      condition     = local.effective.auto_init || (var.gitignore_template == null && var.license_template == null)
      error_message = "gitignore_template and license_template can only be set when auto_init is true."
    }
  }
}

resource "github_repository_vulnerability_alerts" "this" {
  count = local.effective.vulnerability_alerts ? 1 : 0

  repository = github_repository.this.name
  enabled    = true
}

resource "github_repository_pages" "this" {
  count = var.enable_pages ? 1 : 0

  repository = github_repository.this.name
  build_type = "workflow"
}

# Default-branch protection as a repository ruleset (ADR-0045), replacing
# classic branch protection. Each profile knob maps one-to-one: review count
# -> pull_request, status checks -> required_status_checks (strict), enable
# flag -> count. policy.enforce_admins = false keeps the classic behaviour of letting
# organization admins bypass.
resource "github_repository_ruleset" "default" {
  count = local.effective.enable_branch_protection ? 1 : 0

  repository  = github_repository.this.name
  name        = var.default_branch
  target      = "branch"
  enforcement = "active"

  conditions {
    ref_name {
      include = ["~DEFAULT_BRANCH"]
      exclude = []
    }
  }

  dynamic "bypass_actors" {
    for_each = local.effective.enforce_admins ? [] : [1]

    content {
      actor_id    = 1 # organization admin role
      actor_type  = "OrganizationAdmin"
      bypass_mode = "always"
    }
  }

  rules {
    deletion         = true
    non_fast_forward = true

    required_signatures = local.effective.require_signed_commits

    pull_request {
      required_approving_review_count = local.effective.required_approving_review_count
      require_code_owner_review       = local.effective.require_code_owner_reviews
    }

    dynamic "required_status_checks" {
      for_each = length(local.effective.required_status_checks) > 0 ? [1] : []

      content {
        strict_required_status_checks_policy = true

        dynamic "required_check" {
          for_each = toset(local.effective.required_status_checks)

          content {
            context = required_check.value
          }
        }
      }
    }
  }
}

# Environments (ADR-0045). Keyed by environment name; none by default.
resource "github_repository_environment" "this" {
  for_each = var.environments

  repository          = github_repository.this.name
  environment         = each.key
  wait_timer          = each.value.wait_timer
  prevent_self_review = each.value.prevent_self_review

  dynamic "reviewers" {
    for_each = length(each.value.reviewer_users) + length(each.value.reviewer_teams) > 0 ? [1] : []

    content {
      users = each.value.reviewer_users
      teams = each.value.reviewer_teams
    }
  }

  dynamic "deployment_branch_policy" {
    for_each = each.value.deployment_branches == null ? [] : [each.value.deployment_branches]

    content {
      protected_branches     = deployment_branch_policy.value.protected_branches
      custom_branch_policies = length(deployment_branch_policy.value.patterns) > 0
    }
  }
}

locals {
  environment_branch_patterns = merge([
    for env, cfg in var.environments : {
      for p in(cfg.deployment_branches == null ? [] : cfg.deployment_branches.patterns) : "${env}/${p}" => { environment = env, pattern = p }
    }
  ]...)

  # The CI role ARNs the plan/apply workflows read (ADR-0042). Derived, so
  # they cannot be mistyped or go stale; var.actions_variables may not set them.
  ci_variables = var.ci == null ? {} : {
    TF_AWS_PLAN_ROLE_ARN  = module.ci[0].plan_role_arn
    TF_AWS_APPLY_ROLE_ARN = module.ci[0].apply_role_arn
  }

  actions_variables = merge(var.actions_variables, local.ci_variables)
}

resource "github_repository_environment_deployment_policy" "this" {
  for_each = local.environment_branch_patterns

  repository     = github_repository.this.name
  environment    = github_repository_environment.this[each.value.environment].environment
  branch_pattern = each.value.pattern
}

resource "github_actions_variable" "this" {
  for_each = local.actions_variables

  repository    = github_repository.this.name
  variable_name = each.key
  value         = each.value
}

# Optional AWS CI role pair for this repo (ADR-0042). The repo's identity
# comes from github_repository.this.name, never from the caller, so a role
# pair cannot be minted for a repo this module does not manage (ADR-0030).
# count-guarded: repos without `ci` plan with no diff.
module "ci" {
  source = "../aws/tf-iams"
  count  = var.ci == null ? 0 : 1

  config            = merge(var.ci.config, { repo_name = github_repository.this.name })
  github_owner      = var.ci.github_owner
  oidc_provider_arn = var.ci.oidc_provider_arn
  state_bucket_arn  = var.ci.state_bucket_arn
}
