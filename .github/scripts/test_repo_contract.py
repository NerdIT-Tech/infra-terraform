#!/usr/bin/env python3
"""Table-style tests for repo_contract.py. Run: python3 .github/scripts/test_repo_contract.py"""
import glob
import importlib.util
import pathlib
import sys
import tempfile
import unittest

here = pathlib.Path(__file__).parent
sys.path.insert(0, str(here))
spec = importlib.util.spec_from_file_location("repo_contract", here / "repo_contract.py")
rc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rc)

ROOT = here.parent.parent

# (YAML text, expected value)
YAML_CASES = [
    ("a: 1\n", {"a": "1"}),
    ("a:\n", {"a": None}),
    ("a: ~\nb: null\n", {"a": None, "b": None}),
    ("a: 'x''y'\nb: \"q\\\"r\"\n", {"a": "x'y", "b": 'q"r'}),
    ("a: x # c\nb: 'y # not a comment'\n", {"a": "x", "b": "y # not a comment"}),
    ("# head\n\na:\n  # inner\n  b: c\n", {"a": {"b": "c"}}),
    ("a: [x, 'y', \"z\"]\n", {"a": ["x", "y", "z"]}),
    ("a: []\nb: {}\n", {"a": [], "b": {}}),
    ("a: [x,\n  y]\n", {"a": ["x", "y"]}),
    ("a: {b: c, d: [e]}\n", {"a": {"b": "c", "d": ["e"]}}),
    ("a:\n  - x\n  - 'y'\n", {"a": ["x", "y"]}),
    ("a:\n- x\n- y\nb: z\n", {"a": ["x", "y"], "b": "z"}),
    ("a:\n  - k: v\n    l: w\n  - k: u\n", {"a": [{"k": "v", "l": "w"}, {"k": "u"}]}),
    ("a:\n  - - x\n    - y\n", {"a": [["x", "y"]]}),
    ("a:\n  -\n    k: v\n", {"a": [{"k": "v"}]}),
    ("a: |\n  l1\n  # l2\n\n  l3\nb: x\n", {"a": "l1\n# l2\n\nl3", "b": "x"}),
    ("a: >-\n  l1\n  l2\n# after\nb: x\n", {"a": "l1 l2", "b": "x"}),
    ("a: https://x.y/z\n", {"a": "https://x.y/z"}),
    ("\"on\": x\n", {"on": "x"}),
    ("---\na: b\n", {"a": "b"}),
]

YAML_ERRORS = ["a: b\n  c: d\n", "a: [x\n", "a: [x}\n", "\ta: b\n", "just text\n"]

WORKFLOW = """name: W
on:
  push:
    branches: main
    paths: ["**.tf"]
  pull_request:
  workflow_dispatch: {}
jobs:
  plan:
    name: "Plan"
    runs-on: ubuntu-latest
  apply:
    environment: production
    steps:
      - run: |
          echo "a: b"
  deploy:
    environment:
      name: staging
      url: https://x
  call:
    name: Call
    uses: o/r/.github/workflows/w.yml@abc
"""

HCL = '''
# comment {
locals {
  config_defaults = {
    plan_refs         = ["main"] # trailing
    apply_refs        = []
    plan_environment  = null
    apply_environment = "production"
    count             = 2
    enabled           = true
  }
  computed = "${var.x}-y"
  for_list = [for x in var.y : x]
  multi = [
    "a",  // one
    "b",
  ]
  /* block } comment */
  profiles = {
    iac = { required_status_checks = ["Plan", "Lint / Lint"] }
    none = {
      required_status_checks = []
    }
    expr = { required_status_checks = var.checks }
  }
}

variable "v" {
  description = <<-EOT
    A heredoc with } and " in it.
  EOT
  type = object({ a = optional(string) })
}

module "roles" {
  source = "./m"
  config = {
    repo_name = "infra-terraform"
    "quoted-key" = "q"
  }
  policies = { "x" = data.aws_iam_policy_document.x.json }
}

resource "a" "b" {
  dynamic "required_status_checks" {
    for_each = local.effective.required_status_checks
    content {}
  }
}
'''

HCL_ERRORS = ['locals {\n  a = "x\n}\n', "locals {\n", "}\n", 'x = "a" }\n', "locals {\n  a = [1, 2\n}\n"]


class YamlTests(unittest.TestCase):
    def test_table(self):
        for text, want in YAML_CASES:
            with self.subTest(text=text):
                self.assertEqual(rc.parse_yaml(text), want)

    def test_errors(self):
        for text in YAML_ERRORS:
            with self.subTest(text=text), self.assertRaises(rc.ParseError):
                rc.parse_yaml(text)


class WorkflowTests(unittest.TestCase):
    def setUp(self):
        self.wf = rc.parse_workflow(WORKFLOW, "w.yml")

    def test_triggers(self):
        self.assertEqual(self.wf["on"], {
            "push": {"branches": ["main"], "paths": ["**.tf"]},
            "pull_request": {},
            "workflow_dispatch": {},
        })

    def test_jobs(self):
        jobs = self.wf["jobs"]
        self.assertEqual(list(jobs), ["plan", "apply", "deploy", "call"])
        self.assertEqual((jobs["plan"]["name"], jobs["plan"]["check_name"]), ("Plan", "Plan"))
        self.assertEqual((jobs["apply"]["name"], jobs["apply"]["check_name"]), (None, "apply"))
        self.assertEqual(jobs["apply"]["environment"], "production")
        self.assertEqual(jobs["deploy"]["environment"], "staging")
        self.assertIsNone(jobs["plan"]["environment"])
        self.assertEqual(jobs["call"]["uses"], "o/r/.github/workflows/w.yml@abc")

    def test_on_shorthands(self):
        for text, want in [("on: push\n", {"push": {}}),
                           ("on: [push, pull_request]\n", {"push": {}, "pull_request": {}})]:
            with self.subTest(text=text):
                self.assertEqual(rc.parse_workflow(text + "jobs:\n  a:\n    runs-on: x\n")["on"], want)

    def test_shape_errors(self):
        for text in ["- a\n", "name: x\njobs:\n  a: {}\n", "on: push\n", "on: push\njobs: {}\n"]:
            with self.subTest(text=text), self.assertRaises(rc.ParseError):
                rc.parse_workflow(text)

    def test_missing_file(self):
        with self.assertRaises(rc.ParseError):
            rc.workflow(here / "missing.yml")


class HclTests(unittest.TestCase):
    def setUp(self):
        self.body = rc.parse_hcl(HCL)

    def test_values(self):
        loc = rc.blocks(self.body, "locals")[0]["attrs"]
        self.assertEqual(loc["config_defaults"], {
            "plan_refs": ["main"], "apply_refs": [], "plan_environment": None,
            "apply_environment": "production", "count": 2, "enabled": True,
        })
        self.assertEqual(loc["multi"], ["a", "b"])
        for name in ("computed", "for_list"):
            with self.subTest(name=name):
                self.assertIsInstance(loc[name], rc.Expr)

    def test_blocks_and_labels(self):
        self.assertEqual([(b["type"], b["labels"]) for b in self.body["blocks"]], [
            ("locals", []), ("variable", ["v"]), ("module", ["roles"]), ("resource", ["a", "b"])])
        self.assertEqual(rc.blocks(self.body, "resource", "a")[0]["blocks"][0]["labels"],
                         ["required_status_checks"])

    def test_queries(self):
        self.assertEqual(rc.module_config(self.body, "roles"),
                         {"repo_name": "infra-terraform", "quoted-key": "q"})
        self.assertEqual(rc.config_defaults(self.body)["apply_environment"], "production")
        self.assertEqual(rc.required_status_checks(self.body), {"iac": ["Plan", "Lint / Lint"], "none": []})

    def test_query_errors(self):
        empty = rc.parse_hcl("")
        for call in (lambda: rc.module_config(empty, "roles"),
                     lambda: rc.module_config(self.body, "other"),
                     lambda: rc.config_defaults(empty),
                     lambda: rc.required_status_checks(empty),
                     lambda: rc.terraform(here / "missing.tf")):
            with self.subTest(call=call), self.assertRaises(rc.ParseError):
                call()

    def test_parse_errors(self):
        for text in HCL_ERRORS:
            with self.subTest(text=text), self.assertRaises(rc.ParseError):
                rc.parse_hcl(text)

    def test_directory_reads_every_tf_file(self):
        with tempfile.TemporaryDirectory() as d:
            pathlib.Path(d, "a.tf").write_text('module "roles" {\n  config = { a = "b" }\n}\n')
            pathlib.Path(d, "b.tf").write_text("locals {\n  config_defaults = { c = null }\n}\n")
            pathlib.Path(d, "c.txt").write_text("not hcl {")
            self.assertEqual(rc.module_config(d, "roles"), {"a": "b"})
            self.assertEqual(rc.config_defaults(d), {"c": None})


class RepoFilesTests(unittest.TestCase):
    """Every file the guards read parses, with the shape they rely on."""

    def test_every_workflow_parses(self):
        files = sorted(glob.glob(str(ROOT / ".github/workflows/*.yml")))
        self.assertTrue(files)
        for name, wf in rc.workflows(files).items():
            with self.subTest(workflow=name):
                self.assertTrue(wf["on"] and wf["jobs"])

    def test_every_terraform_file_parses(self):
        files = [f for f in ROOT.glob("**/*.tf")
                 if not {".terraform", ".claude"} & set(f.relative_to(ROOT).parts)]
        self.assertTrue(files)
        for f in files:
            with self.subTest(file=str(f.relative_to(ROOT))):
                rc.terraform(f)

    def test_guard_inputs(self):
        self.assertEqual(rc.module_config(ROOT / "trust-root.tf", "infra_terraform_roles")["repo_name"],
                         "infra-terraform")
        self.assertIn("apply_environment", rc.config_defaults(ROOT / "modules/aws/tf-iams"))
        self.assertIn("Plan", rc.required_status_checks(ROOT / "modules/github-repository/main.tf")["terraform_iac"])
        self.assertTrue(rc.filter_patterns(ROOT / rc.terraform_changed.FILTER_FILE))

    def test_filter_errors(self):
        with self.assertRaises(rc.ParseError):
            rc.filter_patterns(here / "missing.yml")


if __name__ == "__main__":
    unittest.main()
