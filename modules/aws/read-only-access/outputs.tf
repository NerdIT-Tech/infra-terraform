output "user_arn" {
  description = "ARN of the operator IAM user."
  value       = local.user_arn
}

output "role_arn" {
  description = "ARN of the read-only IAM role."
  value       = local.role_arn
}

output "switch_role_url" {
  description = "Console link that opens the Switch Role page with the account and role filled in. Sign in as the operator user first."
  value       = "https://signin.aws.amazon.com/switchrole?account=${var.account_id}&roleName=${var.role_name}"
}

output "manager_grant" {
  description = "Inline policy documents that let CI's role pair manage this module's user and role: `plan` reads them and `apply` creates, changes, and deletes them. Every Allow names the exact user or role ARN, attaching is limited to ReadOnlyAccess, and the operator user's credentials, groups, and MFA devices are denied (ADR-0011). Built from inputs only, so it's known at plan time."
  value = {
    plan  = data.aws_iam_policy_document.manager_grant_plan.json
    apply = data.aws_iam_policy_document.manager_grant_apply.json
  }
}
