#!/usr/bin/env python3
"""Table-style tests for check-oidc-trust-contract.py. Run: python3 .github/scripts/test_check_oidc_trust_contract.py"""
import importlib.util
import io
import pathlib
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout

here = pathlib.Path(__file__).parent
sys.path.insert(0, str(here))
spec = importlib.util.spec_from_file_location("chk", here / "check-oidc-trust-contract.py")
chk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chk)

ROOT = here.parent.parent
DEFAULTS = {"plan_refs": ["main"], "apply_refs": [], "plan_environment": None,
            "apply_environment": "production"}
CFG = {"repo_name": "infra-terraform", "state_keys": ["terraform.tfstate"]}


def wf(branches=("main",), apply_env="production", plan_env=None, jobs=("plan", "apply")):
    """A workflow model, as repo_contract.workflow returns it."""
    envs = {"plan": plan_env, "apply": apply_env}
    return {"path": "terraform-apply.yml", "name": "A",
            "on": {"push": {"branches": list(branches), "paths": ["**.tf"]}},
            "jobs": {j: {"id": j, "name": j.title(), "check_name": j.title(),
                         "environment": envs.get(j), "uses": None} for j in jobs}}


# (case, config overrides, workflow model, expect a problem)
CASES = [
    ("defaults match", {}, wf(), False),
    ("apply env renamed in workflow", {}, wf(apply_env="prod"), True),
    ("apply env overridden to match", {"apply_environment": "prod"}, wf(apply_env="prod"), False),
    ("apply env overridden, workflow not", {"apply_environment": "prod"}, wf(), True),
    ("push branch changed", {}, wf(branches=["trunk"]), True),
    ("extra push branch", {}, wf(branches=["main", "release"]), True),
    ("plan_refs overridden to match", {"plan_refs": ["trunk"]}, wf(branches=["trunk"]), False),
    ("plan job gains environment", {}, wf(plan_env="staging"), True),
    ("plan_environment matches", {"plan_environment": "staging"}, wf(plan_env="staging"), False),
    ("no plan job", {}, wf(jobs=["apply"]), True),
    ("no apply job", {}, wf(jobs=["plan"]), True),
]


def run_main(argv):
    out, err = io.StringIO(), io.StringIO()
    with redirect_stdout(out), redirect_stderr(err):
        code = chk.main(argv)
    return code, out.getvalue() + err.getvalue()


class Rules(unittest.TestCase):
    def test_table(self):
        for name, override, model, want in CASES:
            with self.subTest(name):
                found = chk.problems({**CFG, **override}, DEFAULTS, model)
                self.assertEqual(bool(found), want, found)


class Main(unittest.TestCase):
    def test_repo_files_pass(self):
        self.assertEqual(run_main([str(ROOT / p) for p in chk.DEFAULTS])[0], 0)

    def test_mismatch_exits_1(self):
        text = (ROOT / chk.DEFAULTS[2]).read_text().replace(
            "environment: production", "environment: prod")
        with tempfile.NamedTemporaryFile("w", suffix=".yml") as f:
            f.write(text)
            f.flush()
            code, out = run_main([str(ROOT / chk.DEFAULTS[0]), str(ROOT / chk.DEFAULTS[1]), f.name])
        self.assertEqual(code, 1)
        self.assertIn("::error::OIDC trust contract", out)

    def test_unparsable_exits_2(self):
        args = [str(ROOT / p) for p in chk.DEFAULTS]
        for i in range(3):
            with self.subTest(arg=i):
                bad = list(args)
                bad[i] = str(here / "missing")
                self.assertEqual(run_main(bad)[0], 2)


if __name__ == "__main__":
    unittest.main()
