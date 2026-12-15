variable "profile" {
  description = <<-EOT
    Repository shape. Sets the policy defaults; any explicit argument below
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

variable "auto_init" {
  description = "Override of the profile default (null = use the profile). Initialize the repository with a default branch on creation. Only affects creation -- set to false when importing a repo that already has content, to avoid a spurious plan diff."
  type        = bool
  default     = null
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

variable "has_wiki" {
  description = "Override of the profile default (null = use the profile). Enable the wiki for the repository."
  type        = bool
  default     = null
}

variable "enable_pages" {
  description = "Enable GitHub Pages, built from a GitHub Actions workflow (not the legacy branch-based build)."
  type        = bool
  default     = false
}

variable "has_projects" {
  description = "Override of the profile default (null = use the profile). Enable GitHub Projects for the repository."
  type        = bool
  default     = null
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

variable "allow_squash_merge" {
  description = "Override of the profile default (null = use the profile). Allow squash merges."
  type        = bool
  default     = null
}

variable "allow_merge_commit" {
  description = "Override of the profile default (null = use the profile). Allow merge commits."
  type        = bool
  default     = null
}

variable "allow_rebase_merge" {
  description = "Override of the profile default (null = use the profile). Allow rebase merges."
  type        = bool
  default     = null
}

variable "delete_branch_on_merge" {
  description = "Override of the profile default (null = use the profile). Automatically delete head branches after merge."
  type        = bool
  default     = null
}

variable "vulnerability_alerts" {
  description = "Enable Dependabot vulnerability alerts."
  type        = bool
  default     = true
}

variable "default_branch" {
  description = "Name of the default branch, also used as the branch protection pattern."
  type        = string
  default     = "main"
}

variable "enable_branch_protection" {
  description = "Override of the profile default (null = use the profile). Enable branch protection on the default branch."
  type        = bool
  default     = null
}

variable "required_approving_review_count" {
  description = "Override of the profile default (null = use the profile). Number of approving reviews required before a PR can be merged."
  type        = number
  default     = null
}

variable "require_code_owner_reviews" {
  description = "Require review from a code owner before a PR can be merged."
  type        = bool
  default     = false
}

variable "required_status_checks" {
  description = "Override of the profile default (null = use the profile). List of status check contexts required to pass before merging."
  type        = list(string)
  default     = null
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
