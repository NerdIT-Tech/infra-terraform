output "ci_role_arns" {
  description = "Plan (read-only) and apply (read-write) AWS IAM role ARNs per repo whose module sets `ci` (repositories.tf), e.g. ci_role_arns[\"gitops\"].plan / .apply. Same shape as before ADR-0042; add a repo here when it gains `ci`. Set as that repo's own TF_AWS_PLAN_ROLE_ARN/TF_AWS_APPLY_ROLE_ARN Actions variables."
  value = {
    gitops = module.gitops.ci_role_arns
  }
}

output "state_bucket" {
  description = "S3 bucket holding Terraform state. Set as TF_STATE_BUCKET in this repo's (and every consuming repo's) Actions variables."
  value       = aws_s3_bucket.terraform_state.id
}

output "infra_terraform_role_arns" {
  description = "infra-terraform's own plan (read-only) and apply (read-write) role ARNs. Set as TF_AWS_PLAN_ROLE_ARN/TF_AWS_APPLY_ROLE_ARN in this repo's Actions variables. Every other repo's role ARNs are in ci_role_arns."
  value = {
    plan  = module.infra_terraform_roles.plan_role_arn
    apply = module.infra_terraform_roles.apply_role_arn
  }
}

output "expected_secret_names" {
  description = "Expected Actions secret NAMES (never values) per managed repository, keyed by repo name, from each module call's secret_names (ADR-0052). The scheduled drift check reads this from the plan and flags any live repo whose secret names differ; a live repo with no entry must have none. List every repository module here."
  value = {
    (module.infra_terraform.name)               = module.infra_terraform.expected_secret_names
    (module.servicenow_sdk_for_go.name)         = module.servicenow_sdk_for_go.expected_secret_names
    (module.dot_github.name)                    = module.dot_github.expected_secret_names
    (module.tplink_omada_sdk_for_go.name)       = module.tplink_omada_sdk_for_go.expected_secret_names
    (module.terraform_provider_omada.name)      = module.terraform_provider_omada.expected_secret_names
    (module.pkg_linux.name)                     = module.pkg_linux.expected_secret_names
    (module.secret_lifecycle_orchestrator.name) = module.secret_lifecycle_orchestrator.expected_secret_names
    (module.infra_runners.name)                 = module.infra_runners.expected_secret_names
    (module.devcontainer_features.name)         = module.devcontainer_features.expected_secret_names
    (module.software_factory.name)              = module.software_factory.expected_secret_names
    (module.gitops.name)                        = module.gitops.expected_secret_names
    (module.homeassistant_iac.name)             = module.homeassistant_iac.expected_secret_names
    (module.ai_tools.name)                      = module.ai_tools.expected_secret_names
    (module.adr.name)                           = module.adr.expected_secret_names
  }
}
