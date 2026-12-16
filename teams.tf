# The engineering team (ADR-0049): push access to every managed repo, never
# admin, so its members don't get a repo's Settings tab. The daily account
# gets push access here instead of through default_repository_permission.
resource "github_team" "engineering" {
  name        = "engineering"
  description = "Push access to every repository"
  privacy     = "closed"
}

resource "github_team_membership" "engineering" {
  for_each = toset(["michaeldcanady"])

  team_id  = github_team.engineering.id
  username = each.key
  role     = "member"
}

locals {
  # Every repository module in repositories.tf. Add a new repo here too.
  engineering_repositories = toset([
    module.infra_terraform.name,
    module.servicenow_sdk_for_go.name,
    module.dot_github.name,
    module.tplink_omada_sdk_for_go.name,
    module.terraform_provider_omada.name,
    module.pkg_linux.name,
    module.secret_lifecycle_orchestrator.name,
    module.infra_runners.name,
    module.devcontainer_features.name,
    module.software_factory.name,
    module.gitops.name,
    module.homeassistant_iac.name,
    module.ai_tools.name,
    module.adr.name,
  ])
}

resource "github_team_repository" "engineering" {
  for_each = local.engineering_repositories

  team_id    = github_team.engineering.id
  repository = each.key
  permission = "push"
}
