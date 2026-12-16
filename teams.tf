# The engineering team (ADR-0008): push access to every managed repo, never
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

# One grant per entry in local.repositories (repositories.tf), so a new
# repository gets the grant without another edit here.
resource "github_team_repository" "engineering" {
  for_each = module.repository

  team_id    = github_team.engineering.id
  repository = each.value.name
  permission = "push"
}
