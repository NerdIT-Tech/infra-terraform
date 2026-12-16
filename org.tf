# Organization-level managed objects (ADR-0045): org settings and memberships.
# No teams until a second person joins.
#
# Least privilege for the daily account (ADR-0049): michaeldcanady-admin is the
# break-glass org owner and is not used day to day. Members get read through
# default_repository_permission. Escalate by a plan-gated PR that raises a
# membership's role, and revert it after.
#
# Hand-managed exceptions, kept out of Terraform on purpose:
#   - the "require two-factor authentication" org setting: the GitHub provider
#     has no attribute for it, so it is set in the org's Authentication
#     security page and checked by hand. It is currently OFF.
#   - the Terraform GitHub App itself and its permissions (ADR-0001): managing
#     it from CI would be circular.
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

# Daily account (ADR-0049): a member, not an owner. To escalate, set role to
# "admin" in a plan-gated PR and revert it in another. The resource keeps its
# historical name "owner" so the state address doesn't move.
resource "github_membership" "owner" {
  username = "michaeldcanady"
  role     = "member"

  lifecycle {
    prevent_destroy = true
  }
}

# Break-glass org owner (ADR-0049). Used only when the daily account needs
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

# Break-glass org owner (ADR-0049). Used only when the daily account needs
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
