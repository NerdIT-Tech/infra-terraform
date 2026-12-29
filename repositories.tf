# The repository list: every repository this org manages, keyed by
# repository name (ADR-0005). Each entry holds that repository's arguments to
# modules/github-repository; module "repository" below calls the module once
# per entry. To add a repository, add an entry. teams.tf and the ci_role_arns
# output in outputs.tf read this list, so there's nothing else to update.
#
# Each entry names a `profile` (ADR-0005) -- "standard" when omitted -- and
# states only what differs from it. Profiles live in
# modules/github-repository/main.tf. An omitted argument takes the module's
# default; see modules/github-repository/variables.tf for every argument.
#
# The key is the repository's name and its address in state
# (module.repository["<name>"]). Renaming a key moves state: add a `moved`
# block, or the destroy gate fails the plan (ADR-0006).
#
# Tag repos that are infrastructure/tooling (not an app or library) with
# `topics = ["infrastructure", ...]`, not an `infra-` name prefix: topics can
# change without renaming the repo.
locals {
  repositories = {
    # infra-terraform manages its own repo settings the same way it manages
    # every other repo here -- there's no chicken-and-egg blocking it the way
    # there is for its own AWS credentials (trust-root.tf): the GitHub
    # App (ADR-0001) already has Administration/Contents access to this repo
    # independent of anything Terraform has created, so the normal plan-gated
    # CI pipeline (ADR-0002) can safely apply changes here too. The repo
    # already existed, so this was adopted by an import rather than created
    # fresh -- see ADR-0005.
    "infra-terraform" = {
      description = "Terraform for NerdIT-Tech's GitHub-managed assets -- repositories, CI IAM roles, and GitHub App installation access."
      profile     = "terraform_iac"
      visibility  = "public"
      topics      = ["infrastructure", "terraform"]

      # profile terraform_iac: 0 reviews because solo-maintained today; set
      # required_approving_review_count when a second reviewer is added.

      # The profile's checks plus two that only this repo requires: the
      # guards.yml job and the lint job in terraform-pr.yml. Plan needs the
      # lint job, so a lint failure skips Plan, and GitHub might not block a
      # merge on a skipped check (ADR-0002). The override replaces the
      # profile's list, so it restates the profile's two checks.
      policy = {
        required_status_checks = [
          "Plan",
          "Lint PR title / Lint PR title",
          "Check repo contract",
          "Format, validate, lint, scan",
        ]
        squash_merge_commit_title = "PR_TITLE" # The linted title (ADR-0009).
      }

      # Live objects adopted by import (ADR-0005). Role ARNs come from the
      # trust root; the apply ARN lives in the production environment's own
      # variables, which this repo does not manage yet.
      #
      # The apply role trusts any job in the production environment
      # (ADR-0004), so only main may deploy to it. Without this branch
      # policy, a job on any branch could assume the apply role.
      environments = {
        production = {
          deployment_branches = { patterns = ["main"] }
        }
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
    }

    "servicenow-sdk-for-go" = {
      description = "Go SDK for the ServiceNow REST API."
      visibility  = "public"
      topics      = ["servicenow", "sdk", "go", "golang"]

      gitignore_template = "Go"
      license_template   = "mit" # TODO: confirm license choice
    }

    ".github" = {
      description = "GitHub configuration files."
      visibility  = "public"
      topics      = ["github", "github-actions", "github-templates", "github-workflows"]

      license_template = "mit" # TODO: confirm license choice
    }

    "actions" = {
      description = "Composite actions and reusable workflows shared across NerdIT-Tech repositories."
      visibility  = "public"
      topics      = ["infrastructure", "github-actions", "github-workflows"]

      policy = {
        auto_init = false # History and tags arrive by push from .github, so no initial commit.
      }
    }

    "tplink-omada-sdk-for-go" = {
      description = "Go SDK for the TP-Link Omada Controller API." # TODO: confirm/edit description
      visibility  = "public"
      topics      = ["tplink", "omada", "sdk", "go", "golang"]

      gitignore_template = "Go"
      license_template   = "mit" # TODO: confirm license choice

      policy = {
        required_approving_review_count = 0
      }

      enable_pages = true

      environments = {
        github-pages = { deployment_branches = { patterns = ["main"] } }
      }
    }

    "terraform-provider-omada" = {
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

    "pkg-linux" = {
      description = "" # TODO: confirm/edit description
      profile     = "adopted_legacy"
      visibility  = "public"
      topics      = ["linux", "package-manager", "apt", "yum", "apk", "github-pages"]

      enable_pages = true
      pages_source = { branch = "gh-pages" }

      environments = {
        github-pages = { deployment_branches = { patterns = ["gh-pages"] } }
        production   = {}
      }
    }

    "secret-lifecycle-orchestrator" = {
      description = "" # TODO: confirm/edit description
      profile     = "adopted_legacy"
      visibility  = "public"
      topics      = ["go", "golang", "secrets", "security", "automation"]
    }

    "infra-runners" = {
      description = "" # TODO: confirm/edit description
      profile     = "adopted_legacy"
      visibility  = "public"
      topics      = ["infrastructure"]
    }

    "devcontainer-features" = {
      description = "Centralized Dev Container features shared across NerdIT-Tech repositories."
      visibility  = "public"
      topics      = ["infrastructure", "devcontainer", "devcontainer-features"]

      # The check names are job names in that repo's workflows. No guard here
      # reads another repo's workflows, so nothing here checks the names. Each
      # "X / Y" name ends with the name of a job in NerdIT-Tech/actions. When a
      # workflow pin there moves, confirm that the job names still match.
      # Nobody can bypass these checks (ADR-0008), so a wrong name blocks every
      # merge there until this list changes.
      # Not strict: main runs the tests on every push instead.
      policy = {
        required_status_checks = [
          "Validate feature manifests",
          "Feature tests passed",
          "Audit workflows / Audit workflows",
          "Lint PR title / Lint PR title",
        ]
        strict_required_status_checks         = false
        required_status_checks_integration_id = 15368 # GitHub Actions
        required_status_checks_no_bypass      = true
        squash_merge_commit_title             = "PR_TITLE" # The linted title (ADR-0009).
      }

      environments = {
        factory-agent   = {}
        factory-publish = {}
      }
      actions_variables = {
        FACTORY_APP_SLUG = "michaeldcanady-sandcastle-bot"
        RELEASER_APP_ID  = "4823850"
      }
    }

    "software-factory" = {
      description = "The software factory: agent workflows that turn triaged issues into reviewed pull requests, shared across NerdIT-Tech repositories."
      visibility  = "public"
      topics      = ["infrastructure", "software-factory"]
      # The check names are the job names in that repo's ci workflow. No guard
      # here reads another repo's workflows, so a test there pins the names.
      # Not strict: main runs the full checks on every push instead.
      policy = {
        auto_init                             = false # History arrives by push, so no initial commit.
        required_status_checks                = ["Typecheck and test", "Mutation score", "Skill pins"]
        strict_required_status_checks         = false
        required_status_checks_integration_id = 15368 # GitHub Actions
      }

      environments = {
        factory-agent   = {}
        factory-publish = {}
      }
      actions_variables = {
        FACTORY_APP_SLUG = "michaeldcanady-sandcastle-bot"
      }
    }

    "gitops" = {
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

      # AWS plan/apply role pair (ADR-0005). The OIDC provider and state bucket
      # live in trust-root.tf (same state, ADR-0003).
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
          # gitops's plan jobs declare `environment: homelab-plan` and its
          # apply jobs `environment: homelab-apply`, so each role trusts only
          # its own phase's environment (ADR-0004; gitops ADR 0005).
          plan_environment  = "homelab-plan"
          apply_environment = "homelab-apply"
        }
      }

      # TF_AWS_PLAN_ROLE_ARN / TF_AWS_APPLY_ROLE_ARN are derived from `ci` above.
      # PORKBUN_API_KEY is deliberately absent: it is a credential stored as a
      # plain variable and belongs in a secret (ADR-0005).
      #
      # Secrets split by phase (gitops ADR 0005), so a plan job never holds
      # apply credentials. The owner sets the values by hand with
      # `gh secret set --env`; .github/expected-secrets.json lists the names.
      # The required reviewer approves a run before its code reaches the
      # self-hosted runner (gitops ADR 0006). homelab-plan admits any branch,
      # so a PR plan or a branch run waits for that approval instead of
      # failing (gitops ADR 0007). The approval is the control: approve only
      # after you read the diff. The runner group still admits only reusable
      # workflows on main. homelab-apply holds the apply credentials, so only
      # main may deploy to it. gitops's adopted_legacy profile protects no
      # branch, so pin main by pattern.
      # prevent_self_review stays off: the owner is the only reviewer.
      environments = {
        homelab-plan = {
          reviewer_users = [64753032] # michaeldcanady
        }
        homelab-apply = {
          reviewer_users      = [64753032] # michaeldcanady
          deployment_branches = { patterns = ["main"] }
        }
        # The exception to the reviewer rule above (gitops ADR 0010): the daily
        # scheduled Drift check runs only reviewed code on main, so an approval
        # would only be a reminder to click. Branch protection on main is the
        # only guard on the root credentials here. No AWS role trusts it: the
        # Drift check reads no Terraform state.
        homelab-drift = {
          deployment_branches = { patterns = ["main"] }
        }
      }
    }

    "homeassistant-iac" = {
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

    "ai-tools" = {
      description = "Agents, skills, and other AI tooling shared across NerdIT-Tech repos."
      visibility  = "public"
      topics      = ["infrastructure", "ai", "agents", "skills"]
    }

    "adr" = {
      description = "Architecture Decision Records (ADRs) at the org level."
      visibility  = "public"
      topics      = ["infrastructure", "adr", "documentation"]
    }
  }

  # Every argument an entry may set: the module's variables except `name`,
  # which is the entry's key. A precondition on the ci_role_arns output
  # (outputs.tf) fails the plan when an entry sets anything else, such as a
  # misspelled argument that lookup() below would otherwise ignore.
  repository_arguments = [
    "profile", "description", "visibility", "homepage_url", "topics",
    "has_issues", "enable_pages", "pages_source", "gitignore_template", "license_template",
    "vulnerability_alerts", "default_branch", "require_code_owner_reviews",
    "enforce_admins", "require_signed_commits", "policy", "ci", "environments",
    "actions_variables",
  ]
}

# One module instance per entry in local.repositories. An argument an entry
# omits passes null, and the module treats a null like an omitted argument:
# every variable with a non-null default is `nullable = false`. Use lookup(),
# not try(): try() returns an unknown value when its result holds any value
# known only after apply, such as gitops's `ci` ARNs, and the module's count
# and for_each then fail the plan.
module "repository" {
  source   = "./modules/github-repository"
  for_each = local.repositories

  name                       = each.key
  profile                    = lookup(each.value, "profile", null)
  description                = lookup(each.value, "description", null)
  visibility                 = each.value.visibility
  homepage_url               = lookup(each.value, "homepage_url", null)
  topics                     = lookup(each.value, "topics", null)
  has_issues                 = lookup(each.value, "has_issues", null)
  enable_pages               = lookup(each.value, "enable_pages", null)
  pages_source               = lookup(each.value, "pages_source", null)
  gitignore_template         = lookup(each.value, "gitignore_template", null)
  license_template           = lookup(each.value, "license_template", null)
  vulnerability_alerts       = lookup(each.value, "vulnerability_alerts", null)
  default_branch             = lookup(each.value, "default_branch", null)
  require_code_owner_reviews = lookup(each.value, "require_code_owner_reviews", null)
  enforce_admins             = lookup(each.value, "enforce_admins", null)
  require_signed_commits     = lookup(each.value, "require_signed_commits", null)
  policy                     = lookup(each.value, "policy", null)
  ci                         = lookup(each.value, "ci", null)
  environments               = lookup(each.value, "environments", null)
  actions_variables          = lookup(each.value, "actions_variables", null)
}
