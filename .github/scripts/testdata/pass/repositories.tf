resource "github_repository" "x" {
}

module "ci_roles" {
  source = "./m"
}
