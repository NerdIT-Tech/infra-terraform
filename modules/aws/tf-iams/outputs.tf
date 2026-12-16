output "plan_role_arn" {
  description = "ARN of the read-only plan IAM role."
  value       = aws_iam_role.this["plan"].arn
}

output "apply_role_arn" {
  description = "ARN of the read-write apply IAM role."
  value       = aws_iam_role.this["apply"].arn
}

output "plan_role_name" {
  description = "Name of the read-only plan IAM role, for attaching extra inline policies to it from the caller (e.g. aws_iam_role_policy.role)."
  value       = aws_iam_role.this["plan"].name
}

output "apply_role_name" {
  description = "Name of the read-write apply IAM role, for attaching extra inline policies to it from the caller."
  value       = aws_iam_role.this["apply"].name
}

output "role_name_globs" {
  description = "IAM role-name globs matching every role this module's naming convention produces, plan first then apply (\"*-plan\", \"*-apply\"). manager_grant scopes its Allow statements to these. Depends only on the module's constants, never on a resource."
  value       = local.role_name_globs
}

output "manager_grant" {
  description = "Inline policy documents that let a role pair manage every OTHER role pair this module builds, in the same account: `plan` reads them and `apply` creates, changes, and deletes them. `apply` carries the DenySelfModification statement, so the pair that holds the grant can never change its own roles (ADR-0004). Attach it only to the pair that applies the config holding the others, through extra_plan_policies and extra_apply_policies. Built from inputs only, so it's known at plan time and can feed back into this module without a cycle."
  value = {
    plan  = data.aws_iam_policy_document.manager_grant_plan.json
    apply = data.aws_iam_policy_document.manager_grant_apply.json
  }
}
