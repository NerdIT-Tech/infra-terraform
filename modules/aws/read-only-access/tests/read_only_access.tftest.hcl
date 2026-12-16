# Offline tests: plan-only, with a provider that never contacts AWS. Every ARN
# the module renders is built from its inputs, so the policy JSON is known at
# plan time and can be compared exactly.

provider "aws" {
  region                      = "us-east-1"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

variables {
  operator_user_name = "operator"
  account_id         = "123456789012"
}

run "trust_policy_allows_only_the_operator_user_with_mfa" {
  command = plan

  assert {
    condition     = jsondecode(aws_iam_role.read_only.assume_role_policy) == jsondecode(file("${path.module}/tests/fixtures/read_only_trust.json"))
    error_message = "The trust policy must have exactly one principal, the operator user's ARN, and require MFA."
  }
}

run "operator_user_may_only_assume_the_read_only_role_with_mfa" {
  command = plan

  assert {
    condition = jsondecode(aws_iam_user_policy.assume_read_only.policy) == {
      Version = "2012-10-17"
      Statement = [{
        Sid      = "AssumeReadOnlyRoleWithMfa"
        Effect   = "Allow"
        Action   = "sts:AssumeRole"
        Resource = "arn:aws:iam::123456789012:role/read-only"
        Condition = {
          Bool = { "aws:MultiFactorAuthPresent" = "true" }
        }
      }]
    }
    error_message = "The operator user's policy must allow only sts:AssumeRole on the read-only role's ARN, with MFA."
  }
  assert {
    condition     = aws_iam_user_policy.assume_read_only.user == "operator"
    error_message = "The assume-role policy must attach to the operator user."
  }
}

run "role_only_managed_policy_is_read_only_access" {
  command = plan

  assert {
    condition     = aws_iam_role_policy_attachments_exclusive.read_only.policy_arns == toset(["arn:aws:iam::aws:policy/ReadOnlyAccess"])
    error_message = "ReadOnlyAccess must be the role's only managed policy attachment."
  }
  assert {
    condition     = aws_iam_role_policy_attachments_exclusive.read_only.role_name == "read-only"
    error_message = "The exclusive attachment set must target the read-only role."
  }
}

run "destroying_the_role_detaches_its_policies" {
  command = plan

  assert {
    condition     = aws_iam_role.read_only.force_detach_policies == true
    error_message = "The role must set force_detach_policies. The exclusive attachment's destroy is a no-op, so without it DeleteRole fails while ReadOnlyAccess is attached."
  }
}

run "user_and_role_arns_are_built_from_the_inputs" {
  command = plan

  assert {
    condition     = output.user_arn == "arn:aws:iam::123456789012:user/operator" && output.role_arn == "arn:aws:iam::123456789012:role/read-only"
    error_message = "user_arn and role_arn must be built from account_id and the user and role names."
  }
}

# The fixtures were rendered from the grant documents that trust-root.tf
# contained before this module built them, with the same account ID and
# names. Matching them proves the move changed no IAM policy, so trust-root.tf
# needs no hand-apply for it.
run "manager_grant_matches_the_legacy_trust_root_grants" {
  command = plan

  assert {
    condition     = jsondecode(output.manager_grant.apply) == jsondecode(file("${path.module}/tests/fixtures/manager_grant_apply.json"))
    error_message = "manager_grant.apply must equal the legacy apply_manages_read_only_access document."
  }
  assert {
    condition     = jsondecode(output.manager_grant.plan) == jsondecode(file("${path.module}/tests/fixtures/manager_grant_plan.json"))
    error_message = "manager_grant.plan must equal the legacy plan_reads_read_only_access document."
  }
}

# The runs below pin ADR-0011's security invariants one by one, so a reviewer
# sees which one an edit to the fixtures above would break.

run "manager_grant_allows_only_the_exact_user_and_role_arns" {
  command = plan

  variables {
    operator_user_name = "alice"
    role_name          = "inspect"
  }

  assert {
    condition = alltrue([
      for doc in values(output.manager_grant) : alltrue([
        for s in jsondecode(doc).Statement : s.Effect != "Allow" || alltrue([
          for r in flatten([s.Resource]) : contains(["arn:aws:iam::123456789012:user/alice", "arn:aws:iam::123456789012:role/inspect"], r)
        ])
      ])
    ])
    error_message = "Every Allow in manager_grant must name only the operator user's or the role's exact ARN, never a glob, and must follow the names the module is given."
  }
}

run "manager_grant_never_allows_an_inline_role_policy" {
  command = plan

  assert {
    condition = alltrue([
      for doc in values(output.manager_grant) : alltrue([
        for s in jsondecode(doc).Statement : s.Effect != "Allow" || !contains(flatten([s.Action]), "iam:PutRolePolicy")
      ])
    ])
    error_message = "manager_grant must not allow iam:PutRolePolicy: an inline policy could widen the role past ReadOnlyAccess."
  }
}

run "manager_grant_attaches_only_read_only_access" {
  command = plan

  assert {
    condition = alltrue([
      for s in jsondecode(output.manager_grant.apply).Statement :
      try(s.Condition.ArnEquals["iam:PolicyARN"], null) == "arn:aws:iam::aws:policy/ReadOnlyAccess"
      if s.Effect == "Allow" && length(setintersection(flatten([s.Action]), ["iam:AttachRolePolicy", "iam:DetachRolePolicy"])) > 0
    ])
    error_message = "Every Allow of iam:AttachRolePolicy or iam:DetachRolePolicy must carry an ArnEquals iam:PolicyARN condition on ReadOnlyAccess."
  }
  assert {
    condition = one([
      for s in jsondecode(output.manager_grant.apply).Statement : s
      if s.Sid == "DenyAttachOtherThanReadOnlyAccess"
      ]) == {
      Sid       = "DenyAttachOtherThanReadOnlyAccess"
      Effect    = "Deny"
      Action    = "iam:AttachRolePolicy"
      Resource  = "arn:aws:iam::123456789012:role/read-only"
      Condition = { ArnNotEquals = { "iam:PolicyARN" = "arn:aws:iam::aws:policy/ReadOnlyAccess" } }
    }
    error_message = "manager_grant.apply must explicitly deny attaching any policy other than ReadOnlyAccess to the role."
  }
}

run "manager_grant_denies_operator_user_credentials" {
  command = plan

  assert {
    condition = one([
      for s in jsondecode(output.manager_grant.apply).Statement : s
      if s.Sid == "DenyOperatorUserCredentials"
      ]) == {
      Sid      = "DenyOperatorUserCredentials"
      Effect   = "Deny"
      Action   = ["iam:UpdateLoginProfile", "iam:EnableMFADevice", "iam:CreateLoginProfile", "iam:CreateAccessKey"]
      Resource = "arn:aws:iam::123456789012:user/operator"
    }
    error_message = "manager_grant.apply must deny creating a login profile, an access key, or an MFA device for the operator user."
  }
}

run "manager_grant_denies_groups_and_mfa_devices" {
  command = plan

  assert {
    condition = one([
      for s in jsondecode(output.manager_grant.apply).Statement : s
      if s.Sid == "DenyOperatorUserGroupsAndMfaDevices"
      ]) == {
      Sid      = "DenyOperatorUserGroupsAndMfaDevices"
      Effect   = "Deny"
      Action   = ["iam:CreateVirtualMFADevice", "iam:AddUserToGroup"]
      Resource = ["arn:aws:iam::123456789012:mfa/*", "arn:aws:iam::123456789012:group/*"]
    }
    error_message = "manager_grant.apply must deny adding to any group and creating any virtual MFA device: IAM authorizes both against the group or device, not the user."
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

run "switch_role_url_names_the_account_and_role" {
  command = plan

  variables {
    role_name = "inspect"
  }

  assert {
    condition     = output.switch_role_url == "https://signin.aws.amazon.com/switchrole?account=123456789012&roleName=inspect"
    error_message = "The switch-role URL must carry the account ID and the role name."
  }
}

# Names that match tf-iams' role_name_globs would fall inside the per-repo CI
# role permissions, so the module rejects them.
run "role_name_matching_plan_glob_is_rejected" {
  command = plan

  variables {
    role_name = "read-only-plan"
  }

  expect_failures = [var.role_name]
}

run "role_name_matching_apply_glob_is_rejected" {
  command = plan

  variables {
    role_name = "read-only-apply"
  }

  expect_failures = [var.role_name]
}

run "operator_user_name_matching_plan_glob_is_rejected" {
  command = plan

  variables {
    operator_user_name = "operator-plan"
  }

  expect_failures = [var.operator_user_name]
}

run "operator_user_name_matching_apply_glob_is_rejected" {
  command = plan

  variables {
    operator_user_name = "operator-apply"
  }

  expect_failures = [var.operator_user_name]
}

run "max_session_duration_defaults_to_one_hour" {
  command = plan

  assert {
    condition     = aws_iam_role.read_only.max_session_duration == 3600
    error_message = "The role's maximum session duration must default to one hour."
  }
}

run "max_session_duration_is_settable" {
  command = plan

  variables {
    max_session_duration = 14400
  }

  assert {
    condition     = aws_iam_role.read_only.max_session_duration == 14400
    error_message = "max_session_duration must set the role's maximum session duration."
  }
}

run "max_session_duration_outside_aws_range_is_rejected" {
  command = plan

  variables {
    max_session_duration = 60
  }

  expect_failures = [var.max_session_duration]
}
