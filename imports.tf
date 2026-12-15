# Declarative import for infra-terraform's own github_repository resource
# (repositories.tf's module "infra_terraform" block) -- the repo already
# exists, so its first apply must adopt the live resource instead of trying
# to create one with a name GitHub will reject as already taken. Goes
# through the normal PR + plan-gated apply pipeline (ADR-0003): the plan
# shows "1 resource to import", a reviewer approves it like any other
# change, and CI's apply job performs the import. See ADR-0023 and
# the now-deleted import used for gitops's AWS role pair.
#
# Delete this file once a subsequent `terraform plan` comes back clean (0
# to add/change/destroy) -- its job is done at that point, same as the
# now-deleted import for gitops.
import {
  to = module.infra_terraform.github_repository.this
  id = "infra-terraform"
}

# Adoption of live org objects (ADR-0045). Each plan must read "N to import,
# 0 to change" for the objects whose declaration matches live state; delete a
# block once its apply has landed and a later plan is clean.
import {
  to = github_organization_settings.this
  id = "NerdIT-Tech"
}

import {
  to = github_membership.owner
  id = "NerdIT-Tech:michaeldcanady"
}

# The existing, disabled `main` ruleset (ID 19184025). Declared enforcement is
# "active" and it drops the live merge queue, so this import is NOT a no-op:
# the plan shows an in-place update, reviewed deliberately in ADR-0045.
import {
  to = module.infra_terraform.github_repository_ruleset.default[0]
  id = "infra-terraform:19184025"
}

import {
  to = module.infra_terraform.github_repository_environment.this["production"]
  id = "infra-terraform:production"
}
import {
  to = module.software_factory.github_repository_environment.this["factory-agent"]
  id = "software-factory:factory-agent"
}
import {
  to = module.software_factory.github_repository_environment.this["factory-publish"]
  id = "software-factory:factory-publish"
}
import {
  to = module.devcontainer_features.github_repository_environment.this["factory-agent"]
  id = "devcontainer-features:factory-agent"
}
import {
  to = module.devcontainer_features.github_repository_environment.this["factory-publish"]
  id = "devcontainer-features:factory-publish"
}
import {
  to = module.gitops.github_repository_environment.this["homelab"]
  id = "gitops:homelab"
}
import {
  to = module.tplink_omada_sdk_for_go.github_repository_environment.this["github-pages"]
  id = "tplink-omada-sdk-for-go:github-pages"
}
import {
  to = module.tplink_omada_sdk_for_go.github_repository_environment_deployment_policy.this["github-pages/main"]
  id = "tplink-omada-sdk-for-go:github-pages:57449323"
}
import {
  to = module.pkg_linux.github_repository_environment.this["github-pages"]
  id = "pkg-linux:github-pages"
}
import {
  to = module.pkg_linux.github_repository_environment_deployment_policy.this["github-pages/gh-pages"]
  id = "pkg-linux:github-pages:46951324"
}
import {
  to = module.pkg_linux.github_repository_environment.this["production"]
  id = "pkg-linux:production"
}

# Actions variables. infra-terraform's ACME_EMAIL does not exist live yet: set it
# by hand once before the apply (the plan job reads it as TF_VAR_acme_email), or
# the first plan has no value for var.acme_email.
import {
  to = module.infra_terraform.github_actions_variable.this["AWS_REGION"]
  id = "infra-terraform:AWS_REGION"
}
import {
  to = module.infra_terraform.github_actions_variable.this["TF_AWS_PLAN_ROLE_ARN"]
  id = "infra-terraform:TF_AWS_PLAN_ROLE_ARN"
}
import {
  to = module.infra_terraform.github_actions_variable.this["TF_GITHUB_APP_CLIENT_ID"]
  id = "infra-terraform:TF_GITHUB_APP_CLIENT_ID"
}
import {
  to = module.infra_terraform.github_actions_variable.this["TF_GITHUB_APP_ID"]
  id = "infra-terraform:TF_GITHUB_APP_ID"
}
import {
  to = module.infra_terraform.github_actions_variable.this["TF_GITHUB_APP_INSTALLATION_ID"]
  id = "infra-terraform:TF_GITHUB_APP_INSTALLATION_ID"
}
import {
  to = module.infra_terraform.github_actions_variable.this["TF_GITHUB_PLAN_APP_CLIENT_ID"]
  id = "infra-terraform:TF_GITHUB_PLAN_APP_CLIENT_ID"
}
import {
  to = module.infra_terraform.github_actions_variable.this["TF_STATE_BUCKET"]
  id = "infra-terraform:TF_STATE_BUCKET"
}
import {
  to = module.devcontainer_features.github_actions_variable.this["FACTORY_APP_SLUG"]
  id = "devcontainer-features:FACTORY_APP_SLUG"
}
import {
  to = module.devcontainer_features.github_actions_variable.this["RELEASER_APP_ID"]
  id = "devcontainer-features:RELEASER_APP_ID"
}
import {
  to = module.software_factory.github_actions_variable.this["FACTORY_APP_SLUG"]
  id = "software-factory:FACTORY_APP_SLUG"
}
import {
  to = module.gitops.github_actions_variable.this["ACME_EMAIL"]
  id = "gitops:ACME_EMAIL"
}
import {
  to = module.gitops.github_actions_variable.this["TF_AWS_PLAN_ROLE_ARN"]
  id = "gitops:TF_AWS_PLAN_ROLE_ARN"
}
import {
  to = module.gitops.github_actions_variable.this["TF_AWS_APPLY_ROLE_ARN"]
  id = "gitops:TF_AWS_APPLY_ROLE_ARN"
}
