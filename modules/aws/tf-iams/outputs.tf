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
