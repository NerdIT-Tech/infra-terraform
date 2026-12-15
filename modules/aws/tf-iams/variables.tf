variable "github_owner" {
  description = "GitHub organization that owns repo_name. Combined with repo_name in every OIDC sub claim pattern, tolerant of GitHub's immutable subject claims via \"@*\" (ADR-0013)."
  type        = string
}

variable "oidc_provider_arn" {
  description = "ARN of the GitHub Actions OIDC provider (created in trust-root.tf) this role pair's trust policies federate with."
  type        = string
}

variable "state_bucket_arn" {
  description = "ARN of the shared Terraform state S3 bucket."
  type        = string
}

variable "config" {
  description = <<-EOT
    One role pair's settings (ADR-0036). An object; omitted optional keys take
    the defaults in local.config_defaults (main.tf), the only place they are
    written. Unknown keys are rejected by a validation, not silently dropped.

    Required:
      repo_name         Name of the GitHub repository (within var.github_owner)
                        this role pair belongs to. Derives role names
                        ("<repo_name>-plan"/"<repo_name>-apply") and the OIDC
                        sub claim's repo pattern.
      state_keys        list(string). State object keys (within
                        state_bucket_arn) the pair may read (plan) or
                        read/write (apply), plus each key's .tflock companion.

    Optional (default in parentheses):
      plan_refs         list(string), ["main"]. Branch names (no "refs/heads/"
                        prefix) whose push-triggered plan job is trusted, in
                        addition to any pull_request run (always trusted) and
                        plan_environment (if set). Matches the ref-based OIDC
                        sub claim a push-triggered job without a declared
                        `environment:` presents.
      apply_refs        list(string), []. Branch names (no "refs/heads/"
                        prefix) additionally trusted for apply via a ref-based
                        OIDC sub claim. Empty by default: apply trust is
                        environment-only (see apply_environment), matching
                        ADR-0003's required-reviewer gate.

                        WARNING: a branch listed here can assume the
                        read-write apply role from a push-triggered job that
                        never declares `environment:`, bypassing that reviewer
                        gate entirely for this repo. Only set this for a repo
                        whose apply job intentionally runs outside an
                        Environment gate and has some other, equivalent
                        control in place.
      plan_environment  string or null, null. GitHub Actions environment name
                        the plan job declares, if any (ADR-0018). Adds an
                        environment-based sub claim pattern alongside, not
                        instead of, the pull_request/ref ones -- declaring
                        `environment:` on a job replaces its sub claim's
                        shape, so the trust policy has to offer both shapes to
                        match either kind of run.
      apply_environment string, "production". GitHub Actions environment name
                        the apply job's required-reviewer gate is declared
                        under (ADR-0003/ADR-0012).
      plan_workflows    list(string), []. Workflow file names (e.g.
                        "terraform-pr.yml") the plan role's trust is
                        additionally scoped to, matched against the OIDC
                        job_workflow_ref claim (ANDed with the sub claim
                        condition, not a substitute for it). Empty applies no
                        workflow restriction beyond the sub claim.

                        NOTE: unlike the sub claim's "@*" wildcard treatment
                        -- root-caused against a real decoded token, see
                        ADR-0013 -- this claim's exact shape under this org's
                        immutable-subject-claims setting has not been verified
                        against a live token. Confirm it (same debug-step
                        approach ADR-0013 used) before depending on this for a
                        repo where getting it wrong would either wrongly deny
                        a legitimate run or wrongly admit one.
      apply_workflows   list(string), []. Same as plan_workflows, scoping the
                        apply role's trust instead.
  EOT
  # Not an object type on purpose: Terraform silently drops attributes that a
  # type constraint does not list, so a typo such as `plan_ref` would reach
  # the module as "unset" and the default would win. `any` keeps the caller's
  # keys visible to the validations below (ADR-0036).
  type = any

  validation {
    condition     = can(keys(var.config))
    error_message = "config must be an object."
  }

  # The conditions below read the key list and kinds from locals in main.tf
  # (Terraform >= 1.9 lets validations reference them), so keys are written once.
  validation {
    condition     = !can(keys(var.config)) ? true : length(setsubtract(keys(var.config), local.config_allowed_keys)) == 0
    error_message = "config has an unknown key. Allowed: ${join(", ", local.config_allowed_keys)}."
  }

  validation {
    condition     = !can(keys(var.config)) ? true : alltrue([for k in keys(local.config_required) : contains(keys(var.config), k)])
    error_message = "config must set ${join(" and ", keys(local.config_required))}."
  }

  validation {
    condition = !can(keys(var.config)) ? true : alltrue([
      for k, kind in local.config_key_kinds : !contains(keys(var.config), k) || try(
        kind == "nullable_string" ? (var.config[k] == null || can(tostring(var.config[k]))) :
        kind == "string" ? (var.config[k] != null && can(tostring(var.config[k]))) :
        (var.config[k] != null && can(tolist(var.config[k]))),
        false,
      )
    ])
    error_message = "config types: ${join(", ", [for k in sort(keys(local.config_key_kinds)) : "${k} must be ${local.config_key_kinds[k] == "list" ? "a list of strings" : local.config_key_kinds[k] == "string" ? "a non-null string" : "a string or null"}"])}."
  }
}

variable "extra_plan_policies" {
  description = "Extra inline policies to attach to the plan role: map of policy name to policy JSON. Names are part of the IAM object, so keep them stable. Values may depend on this module's own outputs (see ADR-0033)."
  type        = map(string)
  default     = {}
}

variable "extra_apply_policies" {
  description = "Extra inline policies to attach to the apply role: map of policy name to policy JSON. Same rules as extra_plan_policies."
  type        = map(string)
  default     = {}
}
