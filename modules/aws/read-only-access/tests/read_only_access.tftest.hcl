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

run "managed_arns_are_exactly_the_user_and_role" {
  command = plan

  assert {
    condition     = output.managed_arns == ["arn:aws:iam::123456789012:user/operator", "arn:aws:iam::123456789012:role/read-only"]
    error_message = "managed_arns must hold exactly the operator user's ARN, then the read-only role's ARN."
  }
  assert {
    condition     = output.user_arn == "arn:aws:iam::123456789012:user/operator" && output.role_arn == "arn:aws:iam::123456789012:role/read-only"
    error_message = "user_arn and role_arn must be the ARNs in managed_arns."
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
