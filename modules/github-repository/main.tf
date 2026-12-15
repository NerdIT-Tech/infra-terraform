locals {
  # Policy defaults per repository shape (ADR-0029). Every key is overridable
  # by the matching module variable; null means "use the profile".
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

  p = local.profiles[var.profile]

  effective = {
    auto_init                       = var.auto_init != null ? var.auto_init : local.p.auto_init
    has_wiki                        = var.has_wiki != null ? var.has_wiki : local.p.has_wiki
    has_projects                    = var.has_projects != null ? var.has_projects : local.p.has_projects
    allow_squash_merge              = var.allow_squash_merge != null ? var.allow_squash_merge : local.p.allow_squash_merge
    allow_merge_commit              = var.allow_merge_commit != null ? var.allow_merge_commit : local.p.allow_merge_commit
    allow_rebase_merge              = var.allow_rebase_merge != null ? var.allow_rebase_merge : local.p.allow_rebase_merge
    delete_branch_on_merge          = var.delete_branch_on_merge != null ? var.delete_branch_on_merge : local.p.delete_branch_on_merge
    enable_branch_protection        = var.enable_branch_protection != null ? var.enable_branch_protection : local.p.enable_branch_protection
    required_approving_review_count = var.required_approving_review_count != null ? var.required_approving_review_count : local.p.required_approving_review_count
    required_status_checks          = var.required_status_checks != null ? var.required_status_checks : local.p.required_status_checks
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

resource "github_branch_protection" "default" {
  count = local.effective.enable_branch_protection ? 1 : 0

  repository_id = github_repository.this.node_id
  pattern       = var.default_branch

  enforce_admins         = var.enforce_admins
  require_signed_commits = var.require_signed_commits

  required_pull_request_reviews {
    required_approving_review_count = local.effective.required_approving_review_count
    require_code_owner_reviews      = var.require_code_owner_reviews
  }

  dynamic "required_status_checks" {
    for_each = length(local.effective.required_status_checks) > 0 ? [1] : []

    content {
      strict   = true
      contexts = local.effective.required_status_checks
    }
  }
}
