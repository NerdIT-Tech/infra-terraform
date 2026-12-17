# Offline tests of manager_grant: plan-only, with a provider that never
# contacts AWS. Every ARN in the grant is built from inputs, so its JSON is
# known at plan time and can be compared exactly.

provider "aws" {
  region                      = "us-east-1"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

variables {
  github_owner      = "NerdIT-Tech"
  oidc_provider_arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
  state_bucket_arn  = "arn:aws:s3:::state-bucket"
  config = {
    repo_name  = "infra-terraform"
    state_keys = ["terraform.tfstate"]
  }
}

# The infra_terraform_manager_grant_* fixtures were rendered from the
# documents that trust-root.tf contained before this module built them, with
# the same account ID. Matching them proves the move changed no IAM policy,
# so trust-root.tf needs no hand-apply for it.
run "infra_terraform_manager_grant_matches_the_legacy_trust_root_policies" {
  command = plan

  assert {
    condition     = jsondecode(output.manager_grant.apply) == jsondecode(file("${path.module}/tests/fixtures/infra_terraform_manager_grant_apply.json"))
    error_message = "manager_grant.apply must equal the legacy apply_manages_other_repo_roles document."
  }
  assert {
    condition     = jsondecode(output.manager_grant.plan) == jsondecode(file("${path.module}/tests/fixtures/infra_terraform_manager_grant_plan.json"))
    error_message = "manager_grant.plan must equal the legacy plan_reads_other_repo_roles document."
  }
}

# The runs below pin ADR-0004's DenySelfModification invariant one piece at a
# time, so a reviewer sees which piece an edit to the fixtures above would
# break.

run "deny_self_modification_names_this_pairs_own_roles" {
  command = plan

  variables {
    config = {
      repo_name  = "demo"
      state_keys = ["demo/terraform.tfstate"]
    }
  }

  assert {
    condition = one([
      for s in jsondecode(output.manager_grant.apply).Statement : s.Effect == "Deny" ? s.Resource : null
      if s.Sid == "DenySelfModification"
      ]) == [
      "arn:aws:iam::123456789012:role/${aws_iam_role.this["plan"].name}",
      "arn:aws:iam::123456789012:role/${aws_iam_role.this["apply"].name}",
    ]
    error_message = "DenySelfModification must be a Deny on exactly this pair's own plan and apply role ARNs, built from the real role names."
  }
}

run "deny_self_modification_covers_every_allowed_write" {
  command = plan

  # Only iam:GetRole may stay allowed on the pair's own roles: the plan role
  # reads them anyway. Every action that can change a role, or read its
  # policies, is denied.
  assert {
    condition = length(setsubtract(
      flatten([for s in jsondecode(output.manager_grant.apply).Statement : s.Action if s.Effect == "Allow"]),
      concat(["iam:GetRole"], flatten([for s in jsondecode(output.manager_grant.apply).Statement : s.Action if s.Sid == "DenySelfModification"])),
    )) == 0
    error_message = "DenySelfModification must deny every action manager_grant.apply allows, except iam:GetRole."
  }
}

run "manager_grant_allows_only_the_role_name_globs" {
  command = plan

  assert {
    condition = alltrue([
      for doc in values(output.manager_grant) : alltrue([
        for s in jsondecode(doc).Statement : s.Effect != "Allow" || flatten([s.Resource]) == [
          for glob in output.role_name_globs : "arn:aws:iam::123456789012:role/${glob}"
        ]
      ])
    ])
    error_message = "Every Allow in manager_grant must be scoped to the role_name_globs ARNs in the module's account, plan first then apply."
  }
}

run "manager_grant_plan_is_read_only" {
  command = plan

  assert {
    condition = alltrue([
      for s in jsondecode(output.manager_grant.plan).Statement : s.Effect == "Allow" && alltrue([
        for a in flatten([s.Action]) : startswith(a, "iam:Get") || startswith(a, "iam:List")
      ])
    ])
    error_message = "manager_grant.plan must allow only iam:Get* and iam:List* actions."
  }
}

# A role can trust only an OIDC provider in its own account, so the grant
# reads the account ID from the provider's ARN.
run "manager_grant_account_comes_from_the_oidc_provider_arn" {
  command = plan

  variables {
    oidc_provider_arn = "arn:aws:iam::210987654321:oidc-provider/token.actions.githubusercontent.com"
  }

  assert {
    condition = alltrue([
      for doc in values(output.manager_grant) : alltrue([
        for s in jsondecode(doc).Statement : alltrue([
          for r in flatten([s.Resource]) : startswith(r, "arn:aws:iam::210987654321:role/")
        ])
      ])
    ])
    error_message = "manager_grant must build every role ARN in the OIDC provider's account."
  }
}
