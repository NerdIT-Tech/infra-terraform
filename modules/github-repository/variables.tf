# Every variable with a non-null default is `nullable = false`, so passing
# null means "use the default". The root's module "repository"
# (repositories.tf) passes null for each argument a repository entry omits.

variable "profile" {
  description = <<-EOT
    Repository shape. Sets the policy defaults; any attribute set in `policy`
    overrides the profile. See local.profiles in main.tf for the exact values.
      standard      - new repo: squash-only, branch protection on, 1 review.
      adopted_legacy - pre-existing repo adopted as-is: auto_init off, wiki and
                       projects on, every merge method on, branches kept, no
                       branch protection.
      terraform_iac  - Terraform-managed repo gated by the plan pipeline:
                       branch protection, 0 reviews, "Plan" and
                       "Lint PR title / Lint PR title" required.
  EOT
  type        = string
  default     = "standard"
  nullable    = false

  validation {
    condition     = contains(["standard", "adopted_legacy", "terraform_iac"], var.profile)
    error_message = "profile must be one of \"standard\", \"adopted_legacy\", \"terraform_iac\"."
  }
}

variable "name" {
  description = "Repository name."
  type        = string
}

variable "description" {
  description = "Repository description."
  type        = string
  default     = ""
  nullable    = false
}

variable "visibility" {
  description = "Repository visibility: \"public\" or \"private\"."
  type        = string

  validation {
    condition     = contains(["public", "private"], var.visibility)
    error_message = "visibility must be either \"public\" or \"private\"."
  }
}

variable "homepage_url" {
  description = "Repository homepage URL."
  type        = string
  default     = null
}

variable "topics" {
  description = "List of topics to apply to the repository."
  type        = list(string)
  default     = []
  nullable    = false
}

variable "has_issues" {
  description = "Enable GitHub Issues for the repository."
  type        = bool
  default     = true
  nullable    = false
}

variable "enable_pages" {
  description = "Enable GitHub Pages. Unless pages_source is set, a GitHub Actions workflow builds the site."
  type        = bool
  default     = false
  nullable    = false
}

variable "pages_source" {
  description = "Branch and path to publish the GitHub Pages site from, instead of a GitHub Actions workflow (requires enable_pages)."
  type = object({
    branch = string
    path   = optional(string, "/")
  })
  default = null

  validation {
    condition     = var.pages_source == null || var.enable_pages
    error_message = "pages_source can only be set when enable_pages is true."
  }
}

variable "gitignore_template" {
  description = "gitignore template to seed the repository with (requires auto_init)."
  type        = string
  default     = null
}

variable "license_template" {
  description = "License template to seed the repository with (requires auto_init)."
  type        = string
  default     = null
}

variable "vulnerability_alerts" {
  description = "Enable Dependabot vulnerability alerts."
  type        = bool
  default     = true
  nullable    = false
}

variable "default_branch" {
  description = "Name of the default branch, used in the ruleset names (the rulesets target ~DEFAULT_BRANCH)."
  type        = string
  default     = "main"
  nullable    = false
}

variable "require_code_owner_reviews" {
  description = "Require review from a code owner before a PR can be merged."
  type        = bool
  default     = false
  nullable    = false
}

variable "enforce_admins" {
  description = "Enforce branch protection rules on repository administrators."
  type        = bool
  default     = false
  nullable    = false
}

variable "require_signed_commits" {
  description = "Require commits pushed to the default branch to be signed."
  type        = bool
  default     = true
  nullable    = false
}

variable "policy" {
  description = <<-EOT
    Per-repository overrides of the profile's policy defaults (ADR-0005). Set
    only what differs from the profile; an omitted or null attribute uses the
    profile value. Unknown attributes are rejected by the type. The fifteen knobs
    and their profile values are in local.profiles (main.tf):
      auto_init                       bool         create an initial commit; only
                                                   affects creation (set false when
                                                   importing a repo with content)
      has_wiki                        bool         enable the wiki
      has_projects                    bool         enable GitHub Projects
      allow_squash_merge              bool         allow squash merges
      allow_merge_commit              bool         allow merge commits
      allow_rebase_merge              bool         allow rebase merges
      allow_auto_merge                bool         allow `gh pr merge --auto`
      squash_merge_commit_title       string       default title of a squash
                                                   commit: PR_TITLE, or
                                                   COMMIT_OR_PR_TITLE to use the
                                                   commit's message when the pull
                                                   request has one commit (ADR-0009)
      delete_branch_on_merge          bool         delete head branches after merge
      enable_branch_protection        bool         protect the default branch
      required_approving_review_count number       approving reviews required
      required_status_checks          list(string) status check contexts required
      strict_required_status_checks   bool         require a branch to be up to
                                                   date before it merges
      required_status_checks_integration_id
                                      number       ID of the only GitHub App that
                                                   can report the required checks;
                                                   null accepts any app
      required_status_checks_no_bypass
                                      bool         let nobody bypass the required
                                                   checks, organization admins
                                                   included (ADR-0008); needs
                                                   branch protection and at least
                                                   one required check
    Profile values: see local.profiles in main.tf.
  EOT
  type = object({
    auto_init                             = optional(bool)
    has_wiki                              = optional(bool)
    has_projects                          = optional(bool)
    allow_squash_merge                    = optional(bool)
    allow_merge_commit                    = optional(bool)
    allow_rebase_merge                    = optional(bool)
    allow_auto_merge                      = optional(bool)
    squash_merge_commit_title             = optional(string)
    delete_branch_on_merge                = optional(bool)
    enable_branch_protection              = optional(bool)
    required_approving_review_count       = optional(number)
    required_status_checks                = optional(list(string))
    strict_required_status_checks         = optional(bool)
    required_status_checks_integration_id = optional(number)
    required_status_checks_no_bypass      = optional(bool)
  })
  default  = {}
  nullable = false

  validation {
    condition     = var.policy.required_approving_review_count == null ? true : var.policy.required_approving_review_count >= 0 && var.policy.required_approving_review_count <= 6 && var.policy.required_approving_review_count == floor(var.policy.required_approving_review_count)
    error_message = "policy.required_approving_review_count must be an integer from 0 to 6."
  }

  # The provider treats 0 as unset, which would accept a check from any app.
  validation {
    condition     = var.policy.required_status_checks_integration_id == null ? true : var.policy.required_status_checks_integration_id >= 1 && var.policy.required_status_checks_integration_id == floor(var.policy.required_status_checks_integration_id)
    error_message = "policy.required_status_checks_integration_id must be a positive integer."
  }

  validation {
    condition     = var.policy.squash_merge_commit_title == null ? true : contains(["PR_TITLE", "COMMIT_OR_PR_TITLE"], var.policy.squash_merge_commit_title)
    error_message = "policy.squash_merge_commit_title must be PR_TITLE or COMMIT_OR_PR_TITLE."
  }
}

variable "ci" {
  description = <<-EOT
    Optional AWS plan/apply IAM role pair for this repository (ADR-0005).
    Null (default) creates nothing. When set, the module calls
    modules/aws/tf-iams with repo_name taken from this module's own `name`.
      github_owner      GitHub organization that owns the repository.
      oidc_provider_arn ARN of the GitHub Actions OIDC provider.
      state_bucket_arn  ARN of the shared Terraform state bucket.
      config            tf-iams `config` object without repo_name:
                        state_keys (required), plan_refs, apply_refs,
                        plan_environment, apply_environment, plan_workflows,
                        apply_workflows. Defaults and the apply_refs warning
                        live in modules/aws/tf-iams/variables.tf; unknown keys
                        fail the plan there.
  EOT
  type = object({
    github_owner      = string
    oidc_provider_arn = string
    state_bucket_arn  = string
    config            = any
  })
  default = null

  validation {
    condition     = var.ci == null ? true : can(keys(var.ci.config)) && !contains(try(keys(var.ci.config), []), "repo_name")
    error_message = "ci.config must be an object and must not set repo_name; the module supplies it from its own name."
  }
}

variable "environments" {
  description = <<-EOT
    Deployment environments, keyed by environment name (ADR-0005). Default none.
      wait_timer          minutes to wait before a deployment proceeds (0-43200)
      prevent_self_review block the deployer from approving their own run
      reviewer_users      numeric GitHub user IDs who must approve (max 6 across users and teams)
      reviewer_teams      numeric team IDs who must approve
      deployment_branches null = any branch. Otherwise protected_branches = true
                          limits to protected branches, or a non-empty `patterns`
                          list limits to those branch name patterns. Exactly one.
  EOT
  type = map(object({
    wait_timer          = optional(number, 0)
    prevent_self_review = optional(bool, false)
    reviewer_users      = optional(list(number), [])
    reviewer_teams      = optional(list(number), [])
    deployment_branches = optional(object({
      protected_branches = optional(bool, false)
      patterns           = optional(list(string), [])
    }))
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for name, e in var.environments : trimspace(name) != "" && e.wait_timer >= 0 && e.wait_timer <= 43200])
    error_message = "environment names must be non-empty and wait_timer must be 0 to 43200 minutes."
  }

  validation {
    condition     = alltrue([for name, e in var.environments : length(e.reviewer_users) + length(e.reviewer_teams) <= 6])
    error_message = "an environment accepts at most 6 reviewers (users and teams combined)."
  }

  validation {
    condition = alltrue([
      for name, e in var.environments :
      e.deployment_branches == null ? true : (e.deployment_branches.protected_branches != (length(e.deployment_branches.patterns) > 0))
    ])
    error_message = "deployment_branches must set exactly one of protected_branches = true or a non-empty patterns list."
  }
}

variable "actions_variables" {
  description = <<-EOT
    Repository Actions variables, name => value (ADR-0005). Default none. Not for
    secrets: values are stored in state and visible in plans. When `ci` is set,
    TF_AWS_PLAN_ROLE_ARN and TF_AWS_APPLY_ROLE_ARN are derived from the role pair
    and must not be set here.
  EOT
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for k in keys(var.actions_variables) : can(regex("^[A-Za-z_][A-Za-z0-9_]*$", k)) && !startswith(upper(k), "GITHUB_")])
    error_message = "variable names may use letters, digits and underscores, must not start with a digit, and must not start with GITHUB_."
  }

  validation {
    condition     = var.ci == null ? true : length(setintersection(keys(var.actions_variables), ["TF_AWS_PLAN_ROLE_ARN", "TF_AWS_APPLY_ROLE_ARN"])) == 0
    error_message = "TF_AWS_PLAN_ROLE_ARN and TF_AWS_APPLY_ROLE_ARN are derived from `ci`; remove them from actions_variables."
  }
}
