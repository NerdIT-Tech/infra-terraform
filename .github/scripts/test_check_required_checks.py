#!/usr/bin/env python3
"""Table-style tests for check-required-checks.py. Run: python3 .github/scripts/test_check_required_checks.py"""
import importlib.util
import pathlib
import unittest

here = pathlib.Path(__file__).parent
spec = importlib.util.spec_from_file_location("chk", here / "check-required-checks.py")
chk = spec.loader.load_module()

PR_WF = """name: X
on:
  pull_request:
jobs:
  validate:
    name: Format, validate
    runs-on: ubuntu-latest
  plan:
    name: "Plan"
    runs-on: ubuntu-latest
  unnamed:
    runs-on: ubuntu-latest
"""
PUSH_WF = """name: Y
on:
  push:
    branches: [main]
jobs:
  plan:
    name: Plan
    runs-on: ubuntu-latest
"""
TARGET_WF = """name: Z
on:
  pull_request_target:
    types: [opened]
jobs:
  lint-pr-title:
    name: Lint PR title
    uses: o/r/.github/workflows/w.yml@abc
"""
TF = '''
standard = { required_status_checks = [] }
iac = {
  required_status_checks          = ["Plan", "Lint PR title"]
}
'''

# Profiles as in main.tf, with a neighbouring key order that differs per
# profile so the parser cannot lean on positions.
MAIN_TF = '''
locals {
  profiles = {
    standard = {
      required_status_checks = []
      auto_init              = true
    }
    terraform_iac = {
      auto_init = false # { stray brace in a comment
      required_status_checks = ["Plan", "Lint PR title"]
    }
  }
}
'''


def repos(self_policy="", other_policy=""):
    return f'''
module "infra_terraform" {{
  source  = "./modules/github-repository"
  name    = "infra-terraform"
  profile = "terraform_iac"
  environments = {{
    production = {{ name = "not-the-repo" }}
  }}
  {self_policy}
}}

module "other" {{
  source = "./modules/github-repository"
  name   = "other-repo"
  {other_policy}
}}
'''


class Tests(unittest.TestCase):
    def test_parse_required(self):
        self.assertEqual(chk.parse_required_checks(TF), ["Plan", "Lint PR title"])

    def test_job_names(self):
        self.assertEqual(chk.parse_job_names(PR_WF), ["Format, validate", "Plan", "unnamed"])

    def test_ok(self):
        self.assertEqual(chk.missing_checks(["Plan", "Lint PR title"], [PR_WF, TARGET_WF]), [])

    def test_job_id_counts_when_unnamed(self):
        self.assertEqual(chk.missing_checks(["unnamed"], [PR_WF]), [])

    def test_renamed_job_fails(self):
        self.assertEqual(chk.missing_checks(["Plan"], [PR_WF.replace('"Plan"', "Terraform plan")]), ["Plan"])

    def test_push_only_workflow_does_not_count(self):
        self.assertEqual(chk.missing_checks(["Plan"], [PUSH_WF]), ["Plan"])

    def test_missing_workflow_fails(self):
        self.assertEqual(chk.missing_checks(["Lint PR title"], [PR_WF]), ["Lint PR title"])

    # Call-site overrides in repositories.tf (table: case, repositories.tf,
    # expected effective checks, expected source, skipped count, missing).
    OVERRIDE_TABLE = [
        ("no override: profile list", repos(),
         ["Plan", "Lint PR title"], "profile terraform_iac", 0, []),
        ("self override matching a job",
         repos(self_policy='policy = { required_status_checks = ["Plan"] }'),
         ["Plan"], "module.infra_terraform policy override", 0, []),
        ("self override naming a nonexistent check",
         repos(self_policy='policy = { required_status_checks = ["Plan", "Nope"] }'),
         ["Plan", "Nope"], "module.infra_terraform policy override", 0, ["Nope"]),
        ("other repo override is skipped",
         repos(other_policy='policy = { required_status_checks = ["Elsewhere"] }'),
         ["Plan", "Lint PR title"], "profile terraform_iac", 1, []),
        ("multi-line override with comments",
         repos(self_policy='''policy = {
    has_wiki = false # neighbour
    required_status_checks = [
      "Plan",          # trailing comment
      "Lint PR title",
    ]
  }'''),
         ["Plan", "Lint PR title"], "module.infra_terraform policy override", 0, []),
        ("override without the key falls back to the profile",
         repos(self_policy="policy = { allow_auto_merge = true }"),
         ["Plan", "Lint PR title"], "profile terraform_iac", 0, []),
    ]

    def test_overrides(self):
        for case, repos_tf, want, source, n_skipped, missing in self.OVERRIDE_TABLE:
            with self.subTest(case):
                got, src, skipped = chk.self_checks(MAIN_TF, repos_tf, "infra-terraform")
                self.assertEqual(got, want)
                self.assertEqual(src, source)
                self.assertEqual(len(skipped), n_skipped)
                self.assertEqual(chk.missing_checks(got, [PR_WF, TARGET_WF]), missing)

    def test_self_missing_is_layout_error(self):
        got, _, _ = chk.self_checks(MAIN_TF, repos(), "absent-repo")
        self.assertIsNone(got)

    def test_default_profile_is_standard(self):
        parsed = chk.parse_repositories(repos())
        self.assertEqual([(r["name"], r["profile"]) for r in parsed],
                         [("infra-terraform", "terraform_iac"), ("other-repo", "standard")])

    def test_profile_checks(self):
        self.assertEqual(chk.profile_checks(MAIN_TF, "standard"), [])
        self.assertEqual(chk.profile_checks(MAIN_TF, "terraform_iac"), ["Plan", "Lint PR title"])
        self.assertIsNone(chk.profile_checks(MAIN_TF, "absent"))


if __name__ == "__main__":
    unittest.main()
