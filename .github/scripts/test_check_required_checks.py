#!/usr/bin/env python3
"""Table-style tests for check-required-checks.py. Run: python3 .github/scripts/test_check_required_checks.py"""
import importlib.util
import pathlib
import unittest

here = pathlib.Path(__file__).parent
spec = importlib.util.spec_from_file_location("chk", here / "check-required-checks.py")
chk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chk)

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


class Tests(unittest.TestCase):
    def test_parse_required(self):
        self.assertEqual(chk.parse_required_checks(TF), ["Plan", "Lint PR title"])

    def test_job_names(self):
        self.assertEqual(chk.parse_job_names(PR_WF), ["Format, validate", "Plan", "unnamed"])

    def test_ok(self):
        self.assertEqual(
            chk.missing_checks(["Plan", "Lint PR title / Lint PR title"], [PR_WF, TARGET_WF]), [])

    def test_reusable_caller_name_alone_fails(self):
        # GitHub reports a reusable-workflow job as "<caller> / <called job>",
        # never as the caller's bare name (the "Expected" check that never ran).
        self.assertEqual(chk.missing_checks(["Lint PR title"], [TARGET_WF]), ["Lint PR title"])

    def test_reusable_wrong_caller_prefix_fails(self):
        self.assertEqual(
            chk.missing_checks(["Conventional Commits / Lint PR title"], [TARGET_WF]),
            ["Conventional Commits / Lint PR title"])

    def test_reusable_job_names(self):
        self.assertEqual(chk.parse_job_names(TARGET_WF), ["Lint PR title / *"])

    def test_job_id_counts_when_unnamed(self):
        self.assertEqual(chk.missing_checks(["unnamed"], [PR_WF]), [])

    def test_renamed_job_fails(self):
        self.assertEqual(chk.missing_checks(["Plan"], [PR_WF.replace('"Plan"', "Terraform plan")]), ["Plan"])

    def test_push_only_workflow_does_not_count(self):
        self.assertEqual(chk.missing_checks(["Plan"], [PUSH_WF]), ["Plan"])

    def test_missing_workflow_fails(self):
        self.assertEqual(chk.missing_checks(["Lint PR title"], [PR_WF]), ["Lint PR title"])


if __name__ == "__main__":
    unittest.main()
