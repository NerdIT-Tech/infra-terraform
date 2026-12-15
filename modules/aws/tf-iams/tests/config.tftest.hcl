# Offline tests for the single `config` object (ADR-0036): omitted keys take
# the module's defaults, and a misspelled or mistyped key fails instead of
# silently leaving the default in place.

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
}

# Only the two required keys: every default must resolve to the value that
# trust-root.tf used to state explicitly (plan_refs ["main"], apply_refs [],
# plan_environment null, apply_environment "production", no workflows). The
# legacy fixtures are the ground truth, so this also proves omitted == explicit.
run "omitted_keys_resolve_to_the_defaults" {
  command = plan

  variables {
    config = {
      repo_name  = "infra-terraform"
      state_keys = ["terraform.tfstate"]
    }
  }

  assert {
    condition     = jsondecode(data.aws_iam_policy_document.trust["plan"].json) == jsondecode(file("${path.module}/tests/fixtures/infra_terraform_plan_trust.json"))
    error_message = "Defaults must give plan_refs [main], plan_environment null, no plan_workflows."
  }
  assert {
    condition     = jsondecode(data.aws_iam_policy_document.trust["apply"].json) == jsondecode(file("${path.module}/tests/fixtures/infra_terraform_apply_trust.json"))
    error_message = "Defaults must give apply_refs [], apply_environment production, no apply_workflows."
  }
  assert {
    condition     = jsondecode(aws_iam_role_policy.state_access["plan"].policy) == jsondecode(file("${path.module}/tests/fixtures/infra_terraform_plan_state.json")) && jsondecode(aws_iam_role_policy.state_access["apply"].policy) == jsondecode(file("${path.module}/tests/fixtures/infra_terraform_apply_state.json"))
    error_message = "State-access policies must not depend on how defaults are supplied."
  }
  assert {
    condition     = !contains(keys(jsondecode(data.aws_iam_policy_document.trust["plan"].json).Statement[0].Condition.StringLike), "token.actions.githubusercontent.com:job_workflow_ref") && !contains(keys(jsondecode(data.aws_iam_policy_document.trust["apply"].json).Statement[0].Condition.StringLike), "token.actions.githubusercontent.com:job_workflow_ref")
    error_message = "workflows default to [], which adds no job_workflow_ref condition."
  }
  assert {
    condition     = output.environments == { plan = null, apply = "production" }
    error_message = "the environments output must report the defaults: no plan environment, apply production (ADR-0050)."
  }
}

run "set_keys_override_their_defaults" {
  command = plan

  variables {
    config = {
      repo_name         = "demo"
      state_keys        = ["demo/terraform.tfstate"]
      plan_refs         = ["dev"]
      apply_refs        = ["release"]
      plan_environment  = "homelab"
      apply_environment = "homelab"
      plan_workflows    = ["terraform-pr.yml"]
      apply_workflows   = ["terraform-apply.yml"]
    }
  }

  assert {
    condition = jsondecode(data.aws_iam_policy_document.trust["plan"].json).Statement[0].Condition.StringLike == {
      "token.actions.githubusercontent.com:sub"              = ["repo:NerdIT-Tech@*/demo@*:pull_request", "repo:NerdIT-Tech@*/demo@*:ref:refs/heads/dev", "repo:NerdIT-Tech@*/demo@*:environment:homelab"]
      "token.actions.githubusercontent.com:job_workflow_ref" = "NerdIT-Tech/demo/.github/workflows/terraform-pr.yml@*"
    }
    error_message = "plan_refs, plan_environment and plan_workflows must all take effect."
  }
  assert {
    condition = jsondecode(data.aws_iam_policy_document.trust["apply"].json).Statement[0].Condition.StringLike == {
      "token.actions.githubusercontent.com:sub"              = ["repo:NerdIT-Tech@*/demo@*:environment:homelab", "repo:NerdIT-Tech@*/demo@*:ref:refs/heads/release"]
      "token.actions.githubusercontent.com:job_workflow_ref" = "NerdIT-Tech/demo/.github/workflows/terraform-apply.yml@*"
    }
    error_message = "apply_refs, apply_environment and apply_workflows must all take effect."
  }
  assert {
    condition     = output.environments == { plan = "homelab", apply = "homelab" }
    error_message = "the environments output must report the set plan/apply environments (ADR-0050)."
  }
}

run "misspelled_key_is_rejected" {
  command = plan

  variables {
    config = {
      repo_name  = "demo"
      state_keys = ["demo/terraform.tfstate"]
      plan_ref   = ["dev"]
    }
  }

  expect_failures = [var.config]
}

run "missing_required_key_is_rejected" {
  command = plan

  variables {
    config = {
      repo_name = "demo"
    }
  }

  expect_failures = [var.config]
}

run "wrongly_typed_value_is_rejected" {
  command = plan

  variables {
    config = {
      repo_name  = "demo"
      state_keys = ["demo/terraform.tfstate"]
      plan_refs  = "main"
    }
  }

  expect_failures = [var.config]
}

run "null_apply_environment_is_rejected" {
  command = plan

  variables {
    config = {
      repo_name         = "demo"
      state_keys        = ["demo/terraform.tfstate"]
      apply_environment = null
    }
  }

  expect_failures = [var.config]
}

# Types are derived from config_defaults / config_required: a required key and
# a null-defaulted key are checked too, and null is rejected for list keys.
run "wrongly_typed_required_key_is_rejected" {
  command = plan

  variables {
    config = {
      repo_name  = ["demo"]
      state_keys = ["demo/terraform.tfstate"]
    }
  }

  expect_failures = [var.config]
}

run "list_valued_plan_environment_is_rejected" {
  command = plan

  variables {
    config = {
      repo_name        = "demo"
      state_keys       = ["demo/terraform.tfstate"]
      plan_environment = ["homelab"]
    }
  }

  expect_failures = [var.config]
}

run "null_list_key_is_rejected" {
  command = plan

  variables {
    config = {
      repo_name  = "demo"
      state_keys = null
    }
  }

  expect_failures = [var.config]
}
