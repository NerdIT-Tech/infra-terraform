locals {
  # Policy defaults per repository shape (ADR-0005). Every key is overridable
  # through var.policy (ADR-0005); a null or omitted attribute means "use the
  # profile". To add a knob: add the key to each profile below and one
  # optional(...) attribute to var.policy.
  profiles = {
    standard = {
      auto_init                             = true
      has_wiki                              = false
      has_projects                          = false
      allow_squash_merge                    = true
      allow_merge_commit                    = false
      allow_rebase_merge                    = false
      allow_auto_merge                      = false
      squash_merge_commit_title             = "COMMIT_OR_PR_TITLE"
      delete_branch_on_merge                = true
      enable_branch_protection              = true
      required_approving_review_count       = 1
      required_status_checks                = []
      strict_required_status_checks         = true
      required_status_checks_integration_id = null
      required_status_checks_no_bypass      = false
    }
    adopted_legacy = {
      auto_init                             = false
      has_wiki                              = true
      has_projects                          = true
      allow_squash_merge                    = true
      allow_merge_commit                    = true
      allow_rebase_merge                    = true
      allow_auto_merge                      = false
      squash_merge_commit_title             = "COMMIT_OR_PR_TITLE"
      delete_branch_on_merge                = false
      enable_branch_protection              = false
      required_approving_review_count       = 1
      required_status_checks                = []
      strict_required_status_checks         = true
      required_status_checks_integration_id = null
      required_status_checks_no_bypass      = false
    }
    # required_status_checks must equal workflow job names; checked offline by
    # .github/scripts/check-required-checks.py (ADR-0002).
    terraform_iac = {
      auto_init                             = false
      has_wiki                              = false
      has_projects                          = false
      allow_squash_merge                    = true
      allow_merge_commit                    = false
      allow_rebase_merge                    = false
      allow_auto_merge                      = false
      squash_merge_commit_title             = "COMMIT_OR_PR_TITLE"
      delete_branch_on_merge                = true
      enable_branch_protection              = true
      required_approving_review_count       = 0
      required_status_checks                = ["Plan", "Lint PR title / Lint PR title"]
      strict_required_status_checks         = true
      required_status_checks_integration_id = null
      required_status_checks_no_bypass      = false
    }
  }

  effective = merge(
    local.profiles[var.profile],
    { for k, v in var.policy : k => v if v != null },
  )

  # The required status checks rule, defined once because either ruleset can
  # hold it.
  required_checks_rule = {
    contexts       = toset(local.effective.required_status_checks)
    integration_id = local.effective.required_status_checks_integration_id
    strict         = local.effective.strict_required_status_checks
  }
}

resource "github_repository" "this" {
  name         = var.name
  description  = var.description
  visibility   = var.visibility
  homepage_url = var.homepage_url
  topics       = var.topics

  has_issues   = var.has_issues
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

  squash_merge_commit_title = local.effective.squash_merge_commit_title

  archive_on_destroy = true

  # Pages is managed via the separate github_repository_pages resource
  # below when enable_pages is set -- ignore_changes here stops this
  # resource's own refresh from fighting that one over the pages block.
  #
  # Two separate guards against losing a repo (ADR-0006, ADR-0005):
  #
  # - prevent_destroy blocks destroying or replacing the resource while this
  #   block exists, e.g. an attribute change that forces a new repo. It does
  #   NOT help when the module instance goes away, because the repo's entry
  #   in local.repositories (repositories.tf) is removed or renamed: the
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

    # On the repository, not on a ruleset: a precondition on a resource with
    # count = 0 never runs, and turning off branch protection plans no ruleset.
    precondition {
      condition     = !local.effective.required_status_checks_no_bypass || (local.effective.enable_branch_protection && length(local.required_checks_rule.contexts) > 0)
      error_message = "policy.required_status_checks_no_bypass needs at least one required status check and enable_branch_protection = true. Without both, no check is enforced."
    }
  }
}

resource "github_repository_vulnerability_alerts" "this" {
  count = var.vulnerability_alerts ? 1 : 0

  repository = github_repository.this.name
  enabled    = true
}

resource "github_repository_pages" "this" {
  count = var.enable_pages ? 1 : 0

  repository = github_repository.this.name
  build_type = var.pages_source == null ? "workflow" : "legacy"

  dynamic "source" {
    for_each = var.pages_source == null ? [] : [var.pages_source]

    content {
      branch = source.value.branch
      path   = source.value.path
    }
  }
}

# Default-branch protection as a repository ruleset (ADR-0005), replacing
# classic branch protection. The profile knobs map as follows: review count ->
# pull_request; status checks, strict flag, and integration ID ->
# required_status_checks; enable flag -> count. enforce_admins = false keeps
# the classic behavior of letting organization admins bypass.
#
# A bypass covers every rule in its ruleset, so there are two shapes
# (ADR-0008):
#
# - required_status_checks_no_bypass = false: this ruleset holds every rule,
#   and an admin who bypasses the review rule bypasses the checks too.
# - required_status_checks_no_bypass = true: the checks move to the
#   required_checks ruleset below, which never has a bypass. This ruleset
#   keeps the other rules, and its admin bypass unless enforce_admins = true.
#   GitHub applies both rulesets to a merge.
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
    for_each = var.enforce_admins ? [] : [1]

    content {
      # GitHub ignores actor_id for OrganizationAdmin and stores none, which
      # the provider reads back as 0. Any other value shows a change on every
      # plan.
      actor_id    = 0
      actor_type  = "OrganizationAdmin"
      bypass_mode = "always"
    }
  }

  rules {
    deletion         = true
    non_fast_forward = true

    required_signatures = var.require_signed_commits

    pull_request {
      required_approving_review_count = local.effective.required_approving_review_count
      require_code_owner_review       = var.require_code_owner_reviews
    }

    dynamic "required_status_checks" {
      for_each = length(local.required_checks_rule.contexts) > 0 && !local.effective.required_status_checks_no_bypass ? [1] : []

      content {
        strict_required_status_checks_policy = local.required_checks_rule.strict

        dynamic "required_check" {
          for_each = local.required_checks_rule.contexts

          content {
            context        = required_check.value
            integration_id = local.required_checks_rule.integration_id
          }
        }
      }
    }
  }
}

# The required status checks on their own, with no bypass_actors, so that nobody
# can merge past them (ADR-0008). A precondition on github_repository.this
# fails the plan when there are no checks to hold.
resource "github_repository_ruleset" "required_checks" {
  count = local.effective.enable_branch_protection && local.effective.required_status_checks_no_bypass ? 1 : 0

  repository  = github_repository.this.name
  name        = "${var.default_branch} required checks"
  target      = "branch"
  enforcement = "active"

  conditions {
    ref_name {
      include = ["~DEFAULT_BRANCH"]
      exclude = []
    }
  }

  rules {
    required_status_checks {
      strict_required_status_checks_policy = local.required_checks_rule.strict

      dynamic "required_check" {
        for_each = local.required_checks_rule.contexts

        content {
          context        = required_check.value
          integration_id = local.required_checks_rule.integration_id
        }
      }
    }
  }
}

# Environments (ADR-0005). Keyed by environment name; none by default.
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

  # The CI role ARNs the plan/apply workflows read (ADR-0005). Derived, so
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

# Optional AWS CI role pair for this repo (ADR-0005). The repo's identity
# comes from github_repository.this.name, never from the caller, so a role
# pair cannot be minted for a repo this module does not manage.
# count-guarded: repos without `ci` plan with no diff.
module "ci" {
  source = "../aws/tf-iams"
  count  = var.ci == null ? 0 : 1

  config            = merge(var.ci.config, { repo_name = github_repository.this.name })
  github_owner      = var.ci.github_owner
  oidc_provider_arn = var.ci.oidc_provider_arn
  state_bucket_arn  = var.ci.state_bucket_arn
}
