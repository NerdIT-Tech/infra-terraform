output "servicenow_sdk_for_go_url" {
  description = "URL of the servicenow-sdk-for-go repository."
  value       = module.servicenow_sdk_for_go.html_url
}

output "ci_role_arns" {
  description = "Plan (read-only) and apply (read-write) AWS IAM role ARNs per repo in local.ci_repositories (ci-roles.tf), e.g. ci_role_arns[\"gitops\"].plan / .apply. Set as that repo's own TF_AWS_PLAN_ROLE_ARN/TF_AWS_APPLY_ROLE_ARN Actions variables. See ADR-0019/ADR-0020/ADR-0031."
  value = {
    for name, mod in module.ci_roles : name => {
      plan  = mod.plan_role_arn
      apply = mod.apply_role_arn
    }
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
