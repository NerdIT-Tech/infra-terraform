# Organization-level managed objects (ADR-0045): org settings and the owner's
# membership. No teams until a second person joins.
#
# Hand-managed exceptions, kept out of Terraform on purpose:
#   - the "require two-factor authentication" org setting: the GitHub provider
#     has no attribute for it, so it is set in the org's Authentication
#     security page and checked by hand. It is currently OFF.
#   - the Terraform GitHub App itself and its permissions (ADR-0001): managing
#     it from CI would be circular.
#   - secret values; only their expected names are declared, as `secret_names`
#     on each repository's module call, and checked by the drift workflow
#     (.github/scripts/check-secret-names.py, ADR-0052).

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

resource "github_membership" "owner" {
  username = "michaeldcanady"
  role     = "admin"

  lifecycle {
    prevent_destroy = true
  }
}
