# AWS CI role pairs for every Terraform-consuming repo except infra-terraform
# itself, whose own plan/apply roles are in trust-root.tf (CI can't
# create or modify the credentials it needs to run itself). Every other
# repo's role pair is generated here, applied through this repo's normal
# plan-gated pipeline (ADR-0003) -- see ADR-0019. The
# role pair itself is built by modules/aws/tf-iams/, one call per
# local.ci_repositories entry -- see ADR-0020 for why this moved from an inline
# for_each block (ADR-0019's original shape) into a module.
#
# To add a repo: add its module to repositories.tf, add an entry to
# local.ci_repositories below (keyed by the CI role-pair name), then
# read its plan/apply ARNs from the ci_role_arns output (outputs.tf) and
# set them as that repo's own TF_AWS_PLAN_ROLE_ARN/TF_AWS_APPLY_ROLE_ARN
# Actions variables. See ADR-0031 for why this is a local, not a variable.

# The OIDC provider and state bucket are managed in trust-root.tf (same
# config and state, ADR-0026), so their ARNs are referenced directly.

# Repos (within github_owner) other than infra-terraform that get their own
# AWS plan/apply IAM role pair, one per entry, named "<repo>-plan" /
# "<repo>-apply" and scoped only to that repo's own state_keys -- no
# cross-repo access, by construction (ADR-0017). Each entry sets repo_name
# to module.<repo>.name, so a typo fails at plan time instead of minting
# roles for a repo this config doesn't manage (ADR-0030).
#
# Entry fields (see modules/aws/tf-iams for defaults; unset fields use them):
#   repo_name, state_keys (list: one Terraform root per service can each have
#   its own state key), plan_refs, apply_refs, plan_environment,
#   apply_environment (ADR-0018), plan_workflows, apply_workflows (ADR-0020).
# Widening apply_refs bypasses the required-reviewer environment gate
# (ADR-0003/ADR-0012) -- read the module's apply_refs warning first.
locals {
  ci_repositories = {
    gitops = {
      repo_name = module.gitops.name
      # gitops/gha-runner/terraform.tfstate deliberately excluded: that
      # service is applied by hand only, never planned/applied by gitops's
      # own CI (see that repo's ADR-0005 and its terraform-pr.yml plan
      # matrix) -- no reason for this role to read it. Add it here if that
      # ever changes.
      state_keys = ["gitops/omada/terraform.tfstate"]
      # gitops's terraform-pr.yml plan job declares `environment: homelab`
      # to reach Proxmox connection secrets/vars scoped to that environment,
      # and its apply job is gated by that same homelab environment, not a
      # "production" one -- see ADR-0018.
      plan_environment  = "homelab"
      apply_environment = "homelab"
    }
  }
}

module "ci_roles" {
  source   = "./modules/aws/tf-iams"
  for_each = local.ci_repositories

  repo_name         = each.value.repo_name
  github_owner      = var.github_owner
  oidc_provider_arn = aws_iam_openid_connect_provider.github_actions.arn
  state_bucket_arn  = aws_s3_bucket.terraform_state.arn
  state_keys        = each.value.state_keys

  # Defaults below mirror modules/aws/tf-iams/variables.tf so entries stay
  # terse; lookup() lets entries differ in which optional fields they set.
  plan_refs         = lookup(each.value, "plan_refs", ["main"])
  apply_refs        = lookup(each.value, "apply_refs", [])
  plan_environment  = lookup(each.value, "plan_environment", null)
  apply_environment = lookup(each.value, "apply_environment", "production")
  plan_workflows    = lookup(each.value, "plan_workflows", [])
  apply_workflows   = lookup(each.value, "apply_workflows", [])
}
