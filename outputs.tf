output "ci_role_arns" {
  description = "Plan (read-only) and apply (read-write) AWS IAM role ARNs per repo whose module sets `ci` (repositories.tf), e.g. ci_role_arns[\"gitops\"].plan / .apply. Add a repo here when it gains `ci`. Set as that repo's own TF_AWS_PLAN_ROLE_ARN/TF_AWS_APPLY_ROLE_ARN Actions variables."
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

output "read_only_access" {
  description = "The read-only role's ARN and a console link that switches to it. Sign in as the operator user with MFA first, then open switch_role_url (README.md#signing-in-to-aws-read-only)."
  value = {
    role_arn        = module.read_only_access.role_arn
    switch_role_url = module.read_only_access.switch_role_url
  }

  # A check block would only warn. This precondition fails the plan instead
  # when the module manages ARNs that trust-root.tf doesn't grant CI's apply
  # role, so the apply can't fail halfway with AccessDenied.
  precondition {
    condition     = module.read_only_access.managed_arns == [local.read_only_access_user_arn, local.read_only_access_role_arn]
    error_message = "module.read_only_access.managed_arns must equal the user and role ARNs that trust-root.tf grants CI's apply role (local.read_only_access_user_arn, local.read_only_access_role_arn)."
  }
}
