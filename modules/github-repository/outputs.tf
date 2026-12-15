output "full_name" {
  description = "Full repository name, in \"owner/name\" form."
  value       = github_repository.this.full_name
}

output "html_url" {
  description = "URL to the repository on github.com."
  value       = github_repository.this.html_url
}

output "node_id" {
  description = "GraphQL global node ID of the repository."
  value       = github_repository.this.node_id
}

output "repo_id" {
  description = "REST API repository ID."
  value       = github_repository.this.repo_id
}

output "name" {
  description = "Repository name (without the owner). Reference this instead of repeating the name as a string so Terraform sees the dependency."
  value       = github_repository.this.name
}

output "ci_role_arns" {
  description = "Plan and apply AWS IAM role ARNs ({ plan, apply }) when var.ci is set, otherwise null. Set them as the repo's TF_AWS_PLAN_ROLE_ARN/TF_AWS_APPLY_ROLE_ARN Actions variables (ADR-0042)."
  value = length(module.ci) == 0 ? null : {
    plan  = module.ci[0].plan_role_arn
    apply = module.ci[0].apply_role_arn
  }
}

output "expected_secret_names" {
  description = "Sorted Actions secret names this repository is expected to hold (var.secret_names; names only, never values). The root expected_secret_names output collects these for the drift check (ADR-0052)."
  value       = sort(tolist(var.secret_names))
}
