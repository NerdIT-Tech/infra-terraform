# Offline tests (mock provider, plan only) pinning what each profile resolves
# to -- the policy ADR-0029 moved out of repositories.tf. Run with
# `terraform -chdir=modules/github-repository test`.

mock_provider "github" {}

variables {
  name       = "t"
  visibility = "public"
}

run "standard_is_default" {
  command = plan

  assert {
    condition = (
      github_repository.this.auto_init == true &&
      github_repository.this.has_wiki == false &&
      github_repository.this.has_projects == false &&
      github_repository.this.allow_squash_merge == true &&
      github_repository.this.allow_merge_commit == false &&
      github_repository.this.allow_rebase_merge == false &&
      github_repository.this.delete_branch_on_merge == true
    )
    error_message = "standard profile repository settings changed"
  }

  assert {
    condition = (
      length(github_branch_protection.default) == 1 &&
      github_branch_protection.default[0].required_pull_request_reviews[0].required_approving_review_count == 1 &&
      length(github_branch_protection.default[0].required_status_checks) == 0
    )
    error_message = "standard profile branch protection changed"
  }
}

run "adopted_legacy" {
  command = plan

  variables {
    profile = "adopted_legacy"
  }

  assert {
    condition = (
      github_repository.this.auto_init == false &&
      github_repository.this.has_wiki == true &&
      github_repository.this.has_projects == true &&
      github_repository.this.allow_squash_merge == true &&
      github_repository.this.allow_merge_commit == true &&
      github_repository.this.allow_rebase_merge == true &&
      github_repository.this.delete_branch_on_merge == false
    )
    error_message = "adopted_legacy profile repository settings changed"
  }

  assert {
    condition     = length(github_branch_protection.default) == 0
    error_message = "adopted_legacy must not enable branch protection"
  }
}

run "terraform_iac" {
  command = plan

  variables {
    profile = "terraform_iac"
  }

  assert {
    condition = (
      github_repository.this.auto_init == false &&
      github_repository.this.allow_squash_merge == true &&
      github_repository.this.allow_merge_commit == false &&
      github_repository.this.allow_rebase_merge == false &&
      github_repository.this.delete_branch_on_merge == true
    )
    error_message = "terraform_iac profile repository settings changed"
  }

  assert {
    condition = (
      length(github_branch_protection.default) == 1 &&
      github_branch_protection.default[0].required_pull_request_reviews[0].required_approving_review_count == 0 &&
      toset(github_branch_protection.default[0].required_status_checks[0].contexts) == toset(["Plan", "Lint PR title"])
    )
    error_message = "terraform_iac branch protection changed"
  }
}

# gitops: adopted_legacy with a few settings trimmed.
run "overrides_beat_profile" {
  command = plan

  variables {
    profile = "adopted_legacy"
    policy = {
      has_wiki               = false
      allow_rebase_merge     = false
      delete_branch_on_merge = true
    }
  }

  assert {
    condition = (
      github_repository.this.has_wiki == false &&
      github_repository.this.allow_rebase_merge == false &&
      github_repository.this.delete_branch_on_merge == true &&
      github_repository.this.has_projects == true &&
      github_repository.this.allow_merge_commit == true
    )
    error_message = "explicit arguments must override the profile; the rest must follow it"
  }
}

# homeassistant-iac: terraform_iac with extra settings.
run "override_on_terraform_iac" {
  command = plan

  variables {
    profile = "terraform_iac"
    policy = {
      has_projects       = true
      allow_merge_commit = true
    }
  }

  assert {
    condition = (
      github_repository.this.has_projects == true &&
      github_repository.this.allow_merge_commit == true &&
      length(github_branch_protection.default) == 1
    )
    error_message = "override on terraform_iac mis-resolved"
  }
}

run "override_can_disable_protection" {
  command = plan

  variables {
    policy = {
      enable_branch_protection = false
    }
  }

  assert {
    condition     = length(github_branch_protection.default) == 0
    error_message = "enable_branch_protection = false must beat the standard profile"
  }
}

# A null attribute inside policy is "not set": the profile value wins.
run "null_policy_attribute_uses_profile" {
  command = plan

  variables {
    profile = "adopted_legacy"
    policy = {
      has_wiki           = null
      allow_merge_commit = false
    }
  }

  assert {
    condition = (
      github_repository.this.has_wiki == true &&
      github_repository.this.allow_merge_commit == false
    )
    error_message = "null policy attribute must fall back to the profile; a set one must still override"
  }
}

run "policy_review_count_and_checks_override" {
  command = plan

  variables {
    policy = {
      required_approving_review_count = 0
      required_status_checks          = ["Plan"]
    }
  }

  assert {
    condition = (
      github_branch_protection.default[0].required_pull_request_reviews[0].required_approving_review_count == 0 &&
      toset(github_branch_protection.default[0].required_status_checks[0].contexts) == toset(["Plan"])
    )
    error_message = "policy review count / status checks must override the profile"
  }
}

run "unknown_profile_rejected" {
  command = plan

  variables {
    profile = "bogus"
  }

  expect_failures = [var.profile]
}

run "template_requires_auto_init" {
  command = plan

  variables {
    profile            = "adopted_legacy"
    gitignore_template = "Go"
  }

  expect_failures = [github_repository.this]
}

# ADR-0030: the `name` output is what other root files reference instead of
# repeating the repository name as a string.
run "name_output_matches_input" {
  command = plan

  assert {
    condition     = output.name == "t"
    error_message = "the name output must equal var.name"
  }
}
