# Add one module block per repository this org manages. To add the next
# repository, copy this block, change the module name/`name`, and adjust
# the other arguments as needed.
#
# Each block names a `profile` (ADR-0029) -- "standard" when omitted -- and
# states only what differs from it. Profiles live in
# modules/github-repository/main.tf.
#
# Tag repos that are infrastructure/tooling (not an app or library) with
# `topics = ["infrastructure", ...]` -- see ADR-0014. This replaces naming
# convention (an `infra-` prefix) as the way to identify them.

# infra-terraform manages its own repo settings the same way it manages
# every other repo here -- there's no chicken-and-egg blocking it the way
# there is for its own AWS credentials (trust-root.tf): the GitHub
# App (ADR-0001) already has Administration/Contents access to this repo
# independent of anything Terraform has created, so the normal plan-gated
# CI pipeline (ADR-0003) can safely apply changes here too. The repo
# already existed, so this is adopted via imports.tf rather than created
# fresh -- see ADR-0023.
module "infra_terraform" {
  source = "./modules/github-repository"

  name        = "infra-terraform"
  description = "Terraform for NerdIT-Tech's GitHub-managed assets -- repositories, CI IAM roles, and GitHub App installation access."
  profile     = "terraform_iac"
  visibility  = "public"
  topics      = ["infrastructure", "terraform"]

  # profile terraform_iac: 0 reviews because solo-maintained today; set
  # required_approving_review_count when a second reviewer is added.

  # Live objects adopted via imports.tf (ADR-0045). Role ARNs come from the
  # trust root; the apply ARN lives in the production environment's own
  # variables, which this repo does not manage yet.
  environments = {
    production = {}
  }
  actions_variables = {
    AWS_REGION                    = "us-east-1"
    TF_AWS_PLAN_ROLE_ARN          = module.infra_terraform_roles.plan_role_arn
    TF_GITHUB_APP_CLIENT_ID       = "Iv23lir23rtj92hugF9J"
    TF_GITHUB_APP_ID              = "4336284"
    TF_GITHUB_APP_INSTALLATION_ID = "147527608"
    TF_GITHUB_PLAN_APP_CLIENT_ID  = "Iv23liQjKwysEd7F3qNI"
    TF_STATE_BUCKET               = aws_s3_bucket.terraform_state.id
  }

  # Expected Actions secret names, never values (ADR-0052).
  secret_names = ["TF_GITHUB_APP_PEM", "TF_GITHUB_APP_PRIVATE_KEY", "TF_GITHUB_PLAN_APP_PRIVATE_KEY"]
}

module "servicenow_sdk_for_go" {
  source = "./modules/github-repository"

  name        = "servicenow-sdk-for-go"
  description = "Go SDK for the ServiceNow REST API."
  visibility  = "public"
  topics      = ["servicenow", "sdk", "go", "golang"]

  gitignore_template = "Go"
  license_template   = "mit" # TODO: confirm license choice
}

module "dot_github" {
  source = "./modules/github-repository"

  name        = ".github"
  description = "GitHub configuration files."
  visibility  = "public"
  topics      = ["github", "github-actions", "github-templates", "github-workflows"]

  license_template = "mit" # TODO: confirm license choice
}

module "tplink_omada_sdk_for_go" {
  source = "./modules/github-repository"

  name        = "tplink-omada-sdk-for-go"
  description = "Go SDK for the TP-Link Omada Controller API." # TODO: confirm/edit description
  visibility  = "public"
  topics      = ["tplink", "omada", "sdk", "go", "golang"]

  gitignore_template = "Go"
  license_template   = "mit" # TODO: confirm license choice

  policy = {
    required_approving_review_count = 0
  }

  # enable_pages is temporarily disabled: the Terraform GitHub App (ADR-0001)
  # doesn't have the Pages repository permission, so `terraform apply` fails
  # with "403 Resource not accessible by integration" on every run until
  # someone with admin access widens the App's permissions on GitHub's side
  # (ADR-0001's consequence: "the two have to be kept in sync manually since
  # the App's grants aren't themselves managed by this Terraform"). Re-enable
  # once that's done -- website/ still ships the docs.yml workflow that needs
  # Pages source set to "GitHub Actions" to publish (#63).
  enable_pages = false
  # (no-op comment: forces a fresh CI plan against current state, since
  # main's terraform-apply.yml run for #64 failed partway through)

  environments = {
    github-pages = { deployment_branches = { patterns = ["main"] } }
  }

  # Expected Actions secret names, never values (ADR-0052).
  secret_names = ["CODECOV_TOKEN"]
}

module "terraform_provider_omada" {
  source = "./modules/github-repository"

  name        = "terraform-provider-omada"
  description = "Terraform provider for the TP-Link Omada Controller API, built on tplink-omada-sdk-for-go." # TODO: confirm/edit description
  visibility  = "public"
  topics      = ["terraform-provider", "omada", "tplink", "go", "golang"]

  # dependabot-merge.yml runs `gh pr merge --auto --squash` (#71).
  policy = {
    allow_auto_merge = true
  }

  gitignore_template = "Go"
  license_template   = "mit" # TODO: confirm license choice
}

module "pkg_linux" {
  source = "./modules/github-repository"

  name        = "pkg-linux"
  description = "" # TODO: confirm/edit description
  profile     = "adopted_legacy"
  visibility  = "public"
  topics      = ["linux", "package-manager", "apt", "yum", "apk", "github-pages"]

  environments = {
    github-pages = { deployment_branches = { patterns = ["gh-pages"] } }
    production   = {}
  }

  # Expected Actions secret names, never values (ADR-0052).
  secret_names = ["GPG_PRIVATE_KEY", "RSA_PRIVATE_KEY"]
}

module "secret_lifecycle_orchestrator" {
  source = "./modules/github-repository"

  name        = "secret-lifecycle-orchestrator"
  description = "" # TODO: confirm/edit description
  profile     = "adopted_legacy"
  visibility  = "public"
  topics      = ["go", "golang", "secrets", "security", "automation"]
}

module "infra_runners" {
  source = "./modules/github-repository"

  name        = "infra-runners"
  description = "" # TODO: confirm/edit description
  profile     = "adopted_legacy"
  visibility  = "public"
  topics      = ["infrastructure"]
}

module "devcontainer_features" {
  source = "./modules/github-repository"

  name        = "devcontainer-features"
  description = "Centralized Dev Container features shared across NerdIT-Tech repositories."
  visibility  = "public"
  topics      = ["infrastructure", "devcontainer", "devcontainer-features"]

  environments = {
    factory-agent   = {}
    factory-publish = {}
  }
  actions_variables = {
    FACTORY_APP_SLUG = "michaeldcanady-sandcastle-bot"
    RELEASER_APP_ID  = "4823850"
  }

  # Expected Actions secret names, never values (ADR-0052).
  secret_names = ["RELEASER_PRIVATE_KEY"]
}

module "software_factory" {
  source = "./modules/github-repository"

  name        = "software-factory"
  description = "The software factory: agent workflows that turn triaged issues into reviewed pull requests, shared across NerdIT-Tech repositories."
  visibility  = "public"
  topics      = ["infrastructure", "software-factory"]
  policy = {
    auto_init = false # History arrives by push, so no initial commit.
  }

  environments = {
    factory-agent   = {}
    factory-publish = {}
  }
  actions_variables = {
    FACTORY_APP_SLUG = "michaeldcanady-sandcastle-bot"
  }
}

module "gitops" {
  source = "./modules/github-repository"

  name        = "gitops"
  description = "" # TODO: confirm/edit description
  profile     = "adopted_legacy"
  visibility  = "public"
  topics      = ["infrastructure"]

  # Adopted legacy, but already trimmed down from the profile.
  policy = {
    has_wiki               = false
    allow_rebase_merge     = false
    delete_branch_on_merge = true
  }

  # AWS plan/apply role pair (ADR-0042). The OIDC provider and state bucket
  # live in trust-root.tf (same state, ADR-0026).
  ci = {
    github_owner      = var.github_owner
    oidc_provider_arn = aws_iam_openid_connect_provider.github_actions.arn
    state_bucket_arn  = aws_s3_bucket.terraform_state.arn
    config = {
      # gitops/gha-runner/terraform.tfstate deliberately excluded: that
      # service is applied by hand only, never planned/applied by gitops's
      # own CI (see that repo's ADR-0005 and its terraform-pr.yml plan
      # matrix) -- no reason for this role to read it. Add it here if that
      # ever changes.
      state_keys = ["gitops/omada/terraform.tfstate"]
      # gitops's terraform-pr.yml plan job declares `environment: homelab`
      # to reach Proxmox connection secrets/vars scoped to that environment,
      # and its apply job is gated by that same homelab environment -- see
      # ADR-0018.
      plan_environment  = "homelab"
      apply_environment = "homelab"
    }
  }

  # TF_AWS_PLAN_ROLE_ARN / TF_AWS_APPLY_ROLE_ARN are derived from `ci` below.
  # PORKBUN_API_KEY is deliberately absent: it is a credential stored as a
  # plain variable and belongs in a secret (ADR-0045).
  environments = {
    homelab = {}
  }

  # Expected Actions secret names, never values (ADR-0052).
  secret_names = ["PORKBUN_API_KEY", "PORKBUN_API_SECRET"]
}

module "homeassistant_iac" {
  source = "./modules/github-repository"

  name        = "homeassistant-iac"
  description = "IaC for Home Assistant deployment and related infrastructure."
  profile     = "terraform_iac"
  visibility  = "public"
  topics      = ["infrastructure", "home-assistant", "terraform", "iac"]

  # profile terraform_iac (0 reviews: solo-maintained today), plus:
  policy = {
    has_projects       = true
    allow_merge_commit = true
  }
}

module "ai_tools" {
  source = "./modules/github-repository"

  name        = "ai-tools"
  description = "Agents, skills, and other AI tooling shared across NerdIT-Tech repos."
  visibility  = "public"
  topics      = ["infrastructure", "ai", "agents", "skills"]
}

module "adr" {
  source = "./modules/github-repository"

  name        = "adr"
  description = "Architecture Decision Records (ADRs) at the org level."
  visibility  = "public"
  topics      = ["infrastructure", "adr", "documentation"]
}
