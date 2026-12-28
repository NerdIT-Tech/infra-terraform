# Organization-level managed objects (ADR-0005): org settings, memberships,
# and the homelab runner group.
# Teams are in teams.tf (ADR-0008).
#
# Least privilege for the daily account (ADR-0008): michaeldcanady-admin is the
# break-glass org owner and is not used day to day. Members get read through
# default_repository_permission, and push through the engineering team. Escalate by a plan-gated PR that raises a
# membership's role, and revert it after.
#
# Hand-managed exceptions, kept out of Terraform on purpose:
#   - the "require two-factor authentication" org setting: the GitHub provider
#     has no attribute for it, so it is set in the org's Authentication
#     security page and checked by hand. It is currently OFF.
#   - the Terraform GitHub App itself and its permissions (ADR-0001): managing
#     it from CI would be circular. Managing the runner group below needs the
#     App's organization permission "Self-hosted runners: Read and write".
#   - secret values; only their expected names are recorded in
#     .github/expected-secrets.json and checked by .github/scripts/check-secret-names.sh.

resource "github_organization_settings" "this" {
  billing_email = "nerdit.tech@gmail.com"
  name          = "NerdIT.Tech"

  default_repository_permission = "read"

  members_can_create_repositories          = true
  members_can_create_public_repositories   = true
  members_can_create_private_repositories  = true
  members_can_create_internal_repositories = false
  members_can_create_pages                 = true
  members_can_create_public_pages          = true
  members_can_create_private_pages         = true
  members_can_fork_private_repositories    = false

  has_organization_projects = true
  has_repository_projects   = true

  web_commit_signoff_required = false

  advanced_security_enabled_for_new_repositories               = false
  dependabot_alerts_enabled_for_new_repositories               = false
  dependabot_security_updates_enabled_for_new_repositories     = false
  dependency_graph_enabled_for_new_repositories                = false
  secret_scanning_enabled_for_new_repositories                 = false
  secret_scanning_push_protection_enabled_for_new_repositories = false

  lifecycle {
    prevent_destroy = true
  }
}

# Daily account (ADR-0008): a member, not an owner. To escalate, set role to
# "admin" in a plan-gated PR and revert it in another. The resource keeps its
# historical name "owner" so the state address doesn't move.
resource "github_membership" "owner" {
  username = "michaeldcanady"
  role     = "member"

  lifecycle {
    prevent_destroy = true
  }
}

# Break-glass org owner (ADR-0008). Used only when the daily account needs
# owner rights and the pipeline cannot grant them, for example a broken CI.
# Creating this sends an owner invitation; it must be accepted before the
# daily account is demoted, so the org always has an accepted owner.
resource "github_membership" "break_glass" {
  username = "michaeldcanady-admin"
  role     = "admin"

  lifecycle {
    prevent_destroy = true
  }
}

# The gitops runner, a self-hosted runner on the homelab cluster, registers in
# this group, so the group decides which jobs can reach the homelab. Only
# gitops, and only the workflows listed in selected_workflows on main, can get
# the runner (gitops's ADR-0006). Without restricted_to_workflows, any workflow
# on any gitops branch, including a PR branch, could get it.
#
# allows_public_repositories must be true because gitops is public. The
# workflow allowlist and the required reviewers on gitops's environments make
# that safe.
locals {
  # Add gitops's plan and apply reusable workflows here when they are built.
  # Pin each entry to @refs/heads/main; the precondition below fails the plan
  # otherwise.
  #
  # Sorted because GitHub sometimes returns the list in alphabetical order, and
  # the provider plans any other order as a change
  # (integrations/terraform-provider-github#3478).
  homelab_runner_workflows = sort([
    "NerdIT-Tech/gitops/.github/workflows/runner-test.yml@refs/heads/main",
    "NerdIT-Tech/gitops/.github/workflows/ansible-check.yml@refs/heads/main",
    "NerdIT-Tech/gitops/.github/workflows/ansible-configure-nodes.yml@refs/heads/main",
    "NerdIT-Tech/gitops/.github/workflows/ansible-drift-check.yml@refs/heads/main",
  ])
}

resource "github_actions_runner_group" "homelab" {
  name                       = "homelab"
  visibility                 = "selected"
  selected_repository_ids    = [module.repository["gitops"].repo_id]
  allows_public_repositories = true
  restricted_to_workflows    = true
  selected_workflows         = local.homelab_runner_workflows

  lifecycle {
    precondition {
      condition = alltrue([
        for w in local.homelab_runner_workflows : endswith(w, "@refs/heads/main")
      ])
      error_message = "Every selected_workflows entry must be pinned to @refs/heads/main."
    }
  }
}
