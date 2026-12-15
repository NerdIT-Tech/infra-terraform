# Offline tests: plan-only, with a provider that never contacts AWS. The
# aws_iam_policy_document data sources are computed locally, so their JSON is
# known at plan time and can be compared exactly.
#
# The infra_terraform_* fixtures were rendered from the hand-rolled policy
# documents that state-backend.tf contained before ADR-0027, so the first
# run below proves the module reproduces infra-terraform's own role pair
# byte-for-byte (no IAM change on migration).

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

run "infra_terraform_own_pair_matches_legacy_policies" {
  command = plan

  variables {
    repo_name         = "infra-terraform"
    state_keys        = ["terraform.tfstate"]
    plan_refs         = ["main"]
    apply_refs        = []
    plan_environment  = null
    apply_environment = "production"
  }

  assert {
    condition     = aws_iam_role.plan.name == "infra-terraform-plan" && aws_iam_role.apply.name == "infra-terraform-apply"
    error_message = "Role names must stay infra-terraform-plan / infra-terraform-apply."
  }
  assert {
    condition     = jsondecode(data.aws_iam_policy_document.plan_trust.json) == jsondecode(file("${path.module}/tests/fixtures/infra_terraform_plan_trust.json"))
    error_message = "Plan trust policy differs from the legacy hand-rolled one."
  }
  assert {
    condition     = jsondecode(data.aws_iam_policy_document.apply_trust.json) == jsondecode(file("${path.module}/tests/fixtures/infra_terraform_apply_trust.json"))
    error_message = "Apply trust policy differs from the legacy hand-rolled one."
  }
  assert {
    condition     = jsondecode(aws_iam_role_policy.plan_state_access.policy) == jsondecode(file("${path.module}/tests/fixtures/infra_terraform_plan_state.json")) && aws_iam_role_policy.plan_state_access.name == "terraform-state-read"
    error_message = "Plan state-access policy differs from the legacy one."
  }
  assert {
    condition     = jsondecode(aws_iam_role_policy.apply_state_access.policy) == jsondecode(file("${path.module}/tests/fixtures/infra_terraform_apply_state.json")) && aws_iam_role_policy.apply_state_access.name == "terraform-state-read-write"
    error_message = "Apply state-access policy differs from the legacy one."
  }
}

run "plan_environment_adds_pattern_alongside_pull_request" {
  command = plan

  variables {
    repo_name        = "demo"
    state_keys       = ["demo/terraform.tfstate"]
    plan_environment = "staging"
  }

  assert {
    condition = jsondecode(data.aws_iam_policy_document.plan_trust.json).Statement[0].Condition.StringLike["token.actions.githubusercontent.com:sub"] == [
      "repo:NerdIT-Tech@*/demo@*:pull_request",
      "repo:NerdIT-Tech@*/demo@*:ref:refs/heads/main",
      "repo:NerdIT-Tech@*/demo@*:environment:staging",
    ]
    error_message = "Plan trust must keep pull_request/ref shapes and add the environment shape."
  }
}

run "apply_is_environment_only_by_default_and_state_is_scoped" {
  command = plan

  variables {
    repo_name  = "demo"
    state_keys = ["a/terraform.tfstate", "b/terraform.tfstate"]
  }

  assert {
    condition     = jsondecode(data.aws_iam_policy_document.apply_trust.json).Statement[0].Condition.StringLike["token.actions.githubusercontent.com:sub"] == "repo:NerdIT-Tech@*/demo@*:environment:production"
    error_message = "Apply trust must be environment-only unless apply_refs is set."
  }
  assert {
    condition     = toset(jsondecode(aws_iam_role_policy.apply_state_access.policy).Statement[2].Resource) == toset(["arn:aws:s3:::state-bucket/a/terraform.tfstate.tflock", "arn:aws:s3:::state-bucket/b/terraform.tfstate.tflock"])
    error_message = "Lockfile grants must cover each state key's .tflock object only."
  }
}
