variable "profile" {
  description = <<-EOT
    Repository shape. Sets the policy defaults; any attribute set in `policy`
    overrides the profile. See ADR-0029 for the exact values.
      standard      - new repo: squash-only, branch protection on, 1 review.
      adopted_legacy - pre-existing repo adopted as-is: auto_init off, wiki and
                       projects on, every merge method on, branches kept, no
                       branch protection.
      terraform_iac  - Terraform-managed repo gated by the plan pipeline:
                       branch protection, 0 reviews, "Plan" and
                       "Lint PR title" required.
  EOT
  type        = string
  default     = "standard"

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
}

variable "has_issues" {
  description = "Enable GitHub Issues for the repository."
  type        = bool
  default     = true
}

variable "enable_pages" {
  description = "Enable GitHub Pages, built from a GitHub Actions workflow (not the legacy branch-based build)."
  type        = bool
  default     = false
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
}

variable "default_branch" {
  description = "Name of the default branch, used as the ruleset's name (the ruleset targets ~DEFAULT_BRANCH)."
  type        = string
  default     = "main"
}

variable "require_code_owner_reviews" {
  description = "Require review from a code owner before a PR can be merged."
  type        = bool
  default     = false
}

variable "enforce_admins" {
  description = "Enforce branch protection rules on repository administrators."
  type        = bool
  default     = false
}

variable "require_signed_commits" {
  description = "Require commits pushed to the default branch to be signed."
  type        = bool
  default     = true
}

variable "policy" {
  description = <<-EOT
    Per-repository overrides of the profile's policy defaults (ADR-0034). Set
    only what differs from the profile; an omitted or null attribute uses the
    profile value. Unknown attributes are rejected by the type. The ten knobs
    and their profile values are the ADR-0029 table:
      auto_init                       bool         create an initial commit; only
                                                   affects creation (set false when
                                                   importing a repo with content)
      has_wiki                        bool         enable the wiki
      has_projects                    bool         enable GitHub Projects
      allow_squash_merge              bool         allow squash merges
      allow_merge_commit              bool         allow merge commits
      allow_rebase_merge              bool         allow rebase merges
      delete_branch_on_merge          bool         delete head branches after merge
      enable_branch_protection        bool         protect the default branch
      required_approving_review_count number       approving reviews required
      required_status_checks          list(string) status check contexts required
    Profile values: see local.profiles in main.tf.
  EOT
  type = object({
    auto_init                       = optional(bool)
    has_wiki                        = optional(bool)
    has_projects                    = optional(bool)
    allow_squash_merge              = optional(bool)
    allow_merge_commit              = optional(bool)
    allow_rebase_merge              = optional(bool)
    delete_branch_on_merge          = optional(bool)
    enable_branch_protection        = optional(bool)
    required_approving_review_count = optional(number)
    required_status_checks          = optional(list(string))
  })
  default = {}

  validation {
    condition     = var.policy.required_approving_review_count == null ? true : var.policy.required_approving_review_count >= 0 && var.policy.required_approving_review_count <= 6 && var.policy.required_approving_review_count == floor(var.policy.required_approving_review_count)
    error_message = "policy.required_approving_review_count must be an integer from 0 to 6."
  }
}

variable "ci" {
  description = <<-EOT
    Optional AWS plan/apply IAM role pair for this repository (ADR-0042).
    Null (default) creates nothing. When set, the module calls
    modules/aws/tf-iams with repo_name taken from this module's own `name`.
      github_owner      GitHub organization that owns the repository.
      oidc_provider_arn ARN of the GitHub Actions OIDC provider.
      state_bucket_arn  ARN of the shared Terraform state bucket.
      config            tf-iams `config` object (ADR-0036) without repo_name:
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
