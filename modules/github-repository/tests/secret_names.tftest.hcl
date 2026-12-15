# Offline tests (mock provider, plan only) for `secret_names` (ADR-0052):
# names pass through to the expected_secret_names output, sorted; the default
# is empty; nothing else is planned from them. Run with
# `terraform -chdir=modules/github-repository test`.

mock_provider "github" {}

variables {
  name       = "t"
  visibility = "public"
}

run "defaults_empty" {
  command = plan

  assert {
    condition     = length(output.expected_secret_names) == 0
    error_message = "expected_secret_names must default to an empty list"
  }
}

run "passes_names_through_sorted" {
  command = plan

  variables {
    secret_names = ["ZED_TOKEN", "ALPHA_KEY"]
  }

  assert {
    condition     = output.expected_secret_names == tolist(["ALPHA_KEY", "ZED_TOKEN"])
    error_message = "expected_secret_names must list secret_names, sorted"
  }
}

run "rejects_github_prefix" {
  command = plan

  variables {
    secret_names = ["GITHUB_TOKEN"]
  }

  expect_failures = [var.secret_names]
}

run "rejects_invalid_characters" {
  command = plan

  variables {
    secret_names = ["not-valid"]
  }

  expect_failures = [var.secret_names]
}
