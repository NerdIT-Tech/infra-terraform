# Apply-mode test against a mocked provider (no AWS contact): role ids are
# only known after apply, so attachment to the right role is asserted here
# rather than in policies.tftest.hcl's plan-only runs.

mock_provider "aws" {
  # The mock would return a random string for rendered policy JSON, which
  # aws_iam_role rejects as an assume-role policy.
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

variables {
  github_owner      = "NerdIT-Tech"
  oidc_provider_arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
  state_bucket_arn  = "arn:aws:s3:::state-bucket"
  config = {
    repo_name  = "demo"
    state_keys = ["demo/terraform.tfstate"]
  }
  extra_plan_policies = {
    "read-other" = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
  }
  extra_apply_policies = {
    "manage-other" = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    "read-other"   = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
  }
}

run "extra_policies_attach_to_the_role_of_their_kind" {
  command = apply

  assert {
    condition     = aws_iam_role_policy.extra["plan/read-other"].role == aws_iam_role.this["plan"].id
    error_message = "extra_plan_policies must attach to the plan role."
  }
  assert {
    condition     = aws_iam_role_policy.extra["apply/manage-other"].role == aws_iam_role.this["apply"].id && aws_iam_role_policy.extra["apply/read-other"].role == aws_iam_role.this["apply"].id
    error_message = "extra_apply_policies must attach to the apply role."
  }
}
