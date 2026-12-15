locals {
  # Policy defaults per repository shape (ADR-0029). Every key is overridable
  # through var.policy (ADR-0034); a null or omitted attribute means "use the
  # profile". To add a knob: add the key to each profile below and one
  # optional(...) attribute to var.policy.
  profiles = {
    standard = {
      auto_init                       = true
      has_wiki                        = false
      has_projects                    = false
      allow_squash_merge              = true
      allow_merge_commit              = false
      allow_rebase_merge              = false
      delete_branch_on_merge          = true
      enable_branch_protection        = true
      required_approving_review_count = 1
      required_status_checks          = []
    }
    adopted_legacy = {
      auto_init                       = false
      has_wiki                        = true
      has_projects                    = true
      allow_squash_merge              = true
      allow_merge_commit              = true
      allow_rebase_merge              = true
      delete_branch_on_merge          = false
      enable_branch_protection        = false
      required_approving_review_count = 1
      required_status_checks          = []
    }
    # required_status_checks must equal workflow job names; checked offline by
    # .github/scripts/check-required-checks.py (ADR-0039).
    terraform_iac = {
      auto_init                       = false
      has_wiki                        = false
      has_projects                    = false
      allow_squash_merge              = true
      allow_merge_commit              = false
      allow_rebase_merge              = false
      delete_branch_on_merge          = true
      enable_branch_protection        = true
      required_approving_review_count = 0
      required_status_checks          = ["Plan", "Lint PR title"]
    }
  }

  effective = merge(
    local.profiles[var.profile],
    { for k, v in var.policy : k => v if v != null },
  )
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
  delete_branch_on_merge = local.effective.delete_branch_on_merge

  # Pages is managed via the separate github_repository_pages resource
  # below when enable_pages is set -- ignore_changes here stops this
  # resource's own refresh from fighting that one over the pages block.
  #
  # prevent_destroy guards against a repo disappearing as a side effect of
  # editing repositories.tf (a module block removed by a bad refactor or a
  # botched merge conflict) -- deleting a GitHub repo through Terraform must
  # be a deliberate two-step act (drop this line in its own reviewed PR,
  # then apply the destroy), never a side effect a normal plan can carry
  # out unnoticed. See ADR-0023.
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
  count = var.vulnerability_alerts ? 1 : 0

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
# flag -> count. enforce_admins = false keeps the classic behaviour of letting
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
    for_each = var.enforce_admins ? [] : [1]

    content {
      actor_id    = 1 # organization admin role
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
