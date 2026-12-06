# Add one module block per GitHub App installation whose repository access
# this repo should manage. See modules/github-app-installation and
# README.md's "Adding a managed App installation" section for the manual
# one-time steps (create the App, install it, note its installation ID)
# that have to happen before a block here has anything to point at --
# GitHub has no API to create the App itself, only to manage which repos
# an already-installed one can see.
#
# module "example_bot" {
#   source = "./modules/github-app-installation"
#
#   installation_id = "12345678"
#   repositories    = ["some-repo", "another-repo"]
# }

# The software factory's GitHub App (michaeldcanady-sandcastle-bot). Access is
# limited to the repositories that run the factory (ADR-0022).
module "factory_app" {
  source = "./modules/github-app-installation"

  installation_id = "189547808"
  repositories    = ["devcontainer-features", "software-factory"]

  # The repository names are plain strings, so Terraform can't infer that the
  # new repository must exist before the grant.
  depends_on = [module.software_factory]
}
