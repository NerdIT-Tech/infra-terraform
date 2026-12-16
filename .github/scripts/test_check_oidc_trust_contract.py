#!/usr/bin/env python3
"""Table-style tests for check-oidc-trust-contract.py. Run: python3 .github/scripts/test_check_oidc_trust_contract.py"""
import importlib.util
import pathlib
import unittest

here = pathlib.Path(__file__).parent
spec = importlib.util.spec_from_file_location("chk", here / "check-oidc-trust-contract.py")
chk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chk)

TRUST = """
module "other" {
  config = { repo_name = "x" }
}

module "infra_terraform_roles" {
  source = "./modules/aws/tf-iams"
  # comment = "ignored"
  config = {
    repo_name  = "infra-terraform"
    state_keys = ["terraform.tfstate"]
    %s
  }
  github_owner = var.github_owner
}
"""
IAMS = """
locals {
  config_defaults = {
    plan_refs         = ["main"]
    apply_refs        = []
    plan_environment  = null
    apply_environment = "production"
  }
}
"""
WF = """name: A
on:
  push:
    branches: %s
    paths:
      - "**.tf"
jobs:
  plan:
    name: Plan
    runs-on: ubuntu-latest
  apply:
    name: Apply
    needs: plan
    environment: %s
    runs-on: ubuntu-latest
"""


def run(override="", branches="[main]", env="production", plan_env=""):
    cfg = chk.module_config(TRUST % override)
    wf_text = WF % (branches, env)
    if plan_env:
        wf_text = wf_text.replace("    name: Plan\n", f"    name: Plan\n    environment: {plan_env}\n")
    return chk.problems(cfg, chk.config_defaults(IAMS), chk.parse_workflow(wf_text))


class Cases(unittest.TestCase):
    def test_table(self):
        cases = [
            ("defaults match", {}, 0),
            ("block-list branches", {"branches": "\n      - main"}, 0),
            ("apply env renamed in workflow", {"env": "prod"}, 1),
            ("apply env overridden to match", {"override": 'apply_environment = "prod"', "env": "prod"}, 0),
            ("apply env overridden, workflow not", {"override": 'apply_environment = "prod"'}, 1),
            ("push branch changed", {"branches": "[trunk]"}, 1),
            ("extra push branch", {"branches": "[main, release]"}, 1),
            ("plan_refs overridden to match", {"override": 'plan_refs = ["trunk"]', "branches": "[trunk]"}, 0),
            ("plan job gains environment", {"plan_env": "staging"}, 1),
            ("plan_environment matches", {"override": 'plan_environment = "staging"', "plan_env": "staging"}, 0),
        ]
        for name, kw, want in cases:
            with self.subTest(name):
                self.assertEqual(len(run(**kw)) > 0, bool(want), run(**kw))

    def test_parsers(self):
        self.assertEqual(chk.module_config(TRUST % "")["repo_name"], "infra-terraform")
        self.assertEqual(chk.config_defaults(IAMS)["plan_environment"], None)
        self.assertIsNone(chk.module_config("module \"z\" {}"))

    def test_repo_files_parse(self):
        root = here.parent.parent
        self.assertEqual(chk.main([str(root / p) for p in chk.DEFAULTS]), 0)


if __name__ == "__main__":
    unittest.main()
