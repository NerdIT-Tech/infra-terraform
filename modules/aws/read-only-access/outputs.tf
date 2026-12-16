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

output "managed_arns" {
  description = "The exact IAM ARNs that CI's apply role may manage for this module, user first then role. The single place that defines that scope, like tf-iams' role_name_globs. Built from inputs only, so it's known at plan time."
  value       = [local.user_arn, local.role_arn]
}
