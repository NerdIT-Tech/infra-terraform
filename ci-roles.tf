# AWS CI role pairs for every Terraform-consuming repo except infra-terraform
# itself, whose own plan/apply roles are in state-backend.tf (CI can't
# create or modify the credentials it needs to run itself). Every other
# repo's role pair is generated here, applied through this repo's normal
# plan-gated pipeline (ADR-0003) -- see ADR-0019. The
# role pair itself is built by modules/aws/tf-iams/, one call per
# var.ci_repositories entry -- see ADR-0020 for why this moved from an inline
# for_each block (ADR-0019's original shape) into a module.
#
# To add a repo: add its module to repositories.tf, list it in
# local.ci_capable_repos below, add an entry to var.ci_repositories
# (variables.tf), then
# read its plan/apply ARNs from the ci_role_arns output (outputs.tf) and
# set them as that repo's own TF_AWS_PLAN_ROLE_ARN/TF_AWS_APPLY_ROLE_ARN
# Actions variables.

# The OIDC provider and state bucket are managed in state-backend.tf (same
# config and state, ADR-0026), so their ARNs are referenced directly.

# Repositories (from repositories.tf) that may get a CI role pair. A
# var.ci_repositories key missing here fails the plan with "Invalid index"
# instead of minting roles for a repo this config doesn't manage (ADR-0030).
locals {
  ci_capable_repos = {
    gitops = module.gitops.name
  }
}

module "ci_roles" {
  source   = "./modules/aws/tf-iams"
  for_each = var.ci_repositories

  repo_name         = local.ci_capable_repos[each.key]
  github_owner      = var.github_owner
  oidc_provider_arn = aws_iam_openid_connect_provider.github_actions.arn
  state_bucket_arn  = aws_s3_bucket.terraform_state.arn
  state_keys        = each.value.state_keys

  plan_refs         = each.value.plan_refs
  apply_refs        = each.value.apply_refs
  plan_environment  = each.value.plan_environment
  apply_environment = each.value.apply_environment
  plan_workflows    = each.value.plan_workflows
  apply_workflows   = each.value.apply_workflows
}
