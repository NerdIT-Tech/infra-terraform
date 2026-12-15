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
  description = "IAM role-name globs matching every role this module's naming convention produces, plan first then apply (\"*-plan\", \"*-apply\"). Callers build \"arn:aws:iam::<account>:role/<glob>\" from these instead of restating the convention. Depends only on the module's constants, never on a resource, so it can feed back into extra_*_policies without a cycle."
  value       = [for kind in ["plan", "apply"] : "*-${local.roles[kind].role_suffix}"]
}

output "environments" {
  description = "GitHub Actions environment names the trust policies accept, after defaults: { plan = string or null, apply = string }. plan is null when the plan role trusts no environment. Callers check these against the environments the repo declares (ADR-0050). Depends only on config, never on a resource."
  value = {
    plan  = local.config.plan_environment
    apply = local.config.apply_environment
  }
}
