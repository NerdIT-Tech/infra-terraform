# Adoption of live org objects (ADR-0005). Each plan must read "N to import,
# 0 to change" for the objects whose declaration matches live state; delete a
# block once its apply has landed and a later plan is clean. The repository,
# org-settings, owner-membership and `main` ruleset imports are gone: their
# applies succeeded (#178, #179). The blocks below wait on a clean apply of
# #180's environments and Actions variables.

import {
  to = module.repository["infra-terraform"].github_repository_environment.this["production"]
  id = "infra-terraform:production"
}
import {
  to = module.repository["software-factory"].github_repository_environment.this["factory-agent"]
  id = "software-factory:factory-agent"
}
import {
  to = module.repository["software-factory"].github_repository_environment.this["factory-publish"]
  id = "software-factory:factory-publish"
}
import {
  to = module.repository["devcontainer-features"].github_repository_environment.this["factory-agent"]
  id = "devcontainer-features:factory-agent"
}
import {
  to = module.repository["devcontainer-features"].github_repository_environment.this["factory-publish"]
  id = "devcontainer-features:factory-publish"
}
import {
  to = module.repository["gitops"].github_repository_environment.this["homelab"]
  id = "gitops:homelab"
}
import {
  to = module.repository["tplink-omada-sdk-for-go"].github_repository_environment.this["github-pages"]
  id = "tplink-omada-sdk-for-go:github-pages"
}
import {
  to = module.repository["tplink-omada-sdk-for-go"].github_repository_environment_deployment_policy.this["github-pages/main"]
  id = "tplink-omada-sdk-for-go:github-pages:57449323"
}
import {
  to = module.repository["pkg-linux"].github_repository_environment.this["github-pages"]
  id = "pkg-linux:github-pages"
}
import {
  to = module.repository["pkg-linux"].github_repository_environment_deployment_policy.this["github-pages/gh-pages"]
  id = "pkg-linux:github-pages:46951324"
}
import {
  to = module.repository["pkg-linux"].github_repository_environment.this["production"]
  id = "pkg-linux:production"
}

# Actions variables.
import {
  to = module.repository["infra-terraform"].github_actions_variable.this["AWS_REGION"]
  id = "infra-terraform:AWS_REGION"
}
import {
  to = module.repository["infra-terraform"].github_actions_variable.this["TF_AWS_PLAN_ROLE_ARN"]
  id = "infra-terraform:TF_AWS_PLAN_ROLE_ARN"
}
import {
  to = module.repository["infra-terraform"].github_actions_variable.this["TF_GITHUB_APP_CLIENT_ID"]
  id = "infra-terraform:TF_GITHUB_APP_CLIENT_ID"
}
import {
  to = module.repository["infra-terraform"].github_actions_variable.this["TF_GITHUB_APP_ID"]
  id = "infra-terraform:TF_GITHUB_APP_ID"
}
import {
  to = module.repository["infra-terraform"].github_actions_variable.this["TF_GITHUB_APP_INSTALLATION_ID"]
  id = "infra-terraform:TF_GITHUB_APP_INSTALLATION_ID"
}
import {
  to = module.repository["infra-terraform"].github_actions_variable.this["TF_GITHUB_PLAN_APP_CLIENT_ID"]
  id = "infra-terraform:TF_GITHUB_PLAN_APP_CLIENT_ID"
}
import {
  to = module.repository["infra-terraform"].github_actions_variable.this["TF_STATE_BUCKET"]
  id = "infra-terraform:TF_STATE_BUCKET"
}
import {
  to = module.repository["devcontainer-features"].github_actions_variable.this["FACTORY_APP_SLUG"]
  id = "devcontainer-features:FACTORY_APP_SLUG"
}
import {
  to = module.repository["devcontainer-features"].github_actions_variable.this["RELEASER_APP_ID"]
  id = "devcontainer-features:RELEASER_APP_ID"
}
import {
  to = module.repository["software-factory"].github_actions_variable.this["FACTORY_APP_SLUG"]
  id = "software-factory:FACTORY_APP_SLUG"
}
import {
  to = module.repository["gitops"].github_actions_variable.this["TF_AWS_PLAN_ROLE_ARN"]
  id = "gitops:TF_AWS_PLAN_ROLE_ARN"
}
import {
  to = module.repository["gitops"].github_actions_variable.this["TF_AWS_APPLY_ROLE_ARN"]
  id = "gitops:TF_AWS_APPLY_ROLE_ARN"
}

# Service IAM users (ADR-0012).
import {
  for_each = toset(["github-terraform", "proxmox-ansible", "proxmox-opentofu"])
  to       = aws_iam_user.service[each.key]
  id       = each.key
}
import {
  for_each = toset(["github-terraform", "proxmox-ansible", "proxmox-opentofu"])
  to       = aws_iam_user_policy_attachments_exclusive.service[each.key]
  id       = each.key
}
import {
  to = aws_iam_policy.homelab_state
  id = "arn:aws:iam::111974299499:policy/homelab-state-read-write"
}
import {
  to = aws_iam_policy.terraform_state
  id = "arn:aws:iam::111974299499:policy/terraform-state-read-write"
}
