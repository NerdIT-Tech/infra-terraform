#!/usr/bin/env python3
"""Table-style tests for check-required-checks.py. Run: python3 .github/scripts/test_check_required_checks.py"""
import importlib.util
import io
import pathlib
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout

here = pathlib.Path(__file__).parent
sys.path.insert(0, str(here))
spec = importlib.util.spec_from_file_location("chk", here / "check-required-checks.py")
chk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chk)

ROOT = here.parent.parent


def job(job_id, name=None, uses=None):
    return {"id": job_id, "name": name, "check_name": name or job_id, "environment": None, "uses": uses}


def wf(events, *jobs):
    """A workflow model, as repo_contract.workflow returns it."""
    return {"path": "w.yml", "name": "W", "on": {e: {} for e in events},
            "jobs": {j["id"]: j for j in jobs}}


PR_WF = wf(["pull_request"], job("validate", "Format, validate"), job("plan", "Plan"), job("unnamed"))
PUSH_WF = wf(["push"], job("plan", "Plan"))
TARGET_WF = wf(["pull_request_target"], job("lint-pr-title", "Lint PR title", uses="o/r/.github/workflows/w.yml@abc"))
RENAMED_WF = wf(["pull_request"], job("plan", "Terraform plan"))

# (case, required checks, workflow models, expected missing)
CASES = [
    ("all reported", ["Plan", "Lint PR title / Lint PR title"], [PR_WF, TARGET_WF], []),
    # GitHub reports a reusable-workflow job as "<caller> / <called job>",
    # never as the caller's bare name (the "Expected" check that never ran).
    ("reusable caller name alone", ["Lint PR title"], [TARGET_WF], ["Lint PR title"]),
    ("reusable wrong caller prefix", ["Conventional Commits / Lint PR title"], [TARGET_WF],
     ["Conventional Commits / Lint PR title"]),
    ("reusable prefix with nothing after", ["Lint PR title / "], [TARGET_WF], ["Lint PR title / "]),
    ("job id counts when unnamed", ["unnamed"], [PR_WF], []),
    ("renamed job", ["Plan"], [RENAMED_WF], ["Plan"]),
    ("push-only workflow does not count", ["Plan"], [PUSH_WF], ["Plan"]),
    ("missing workflow", ["Lint PR title"], [PR_WF], ["Lint PR title"]),
    ("duplicates reported once", ["X", "X"], [PR_WF], ["X"]),
]


def run_main(argv):
    out, err = io.StringIO(), io.StringIO()
    with redirect_stdout(out), redirect_stderr(err):
        code = chk.main(argv)
    return code, out.getvalue() + err.getvalue()


class Rules(unittest.TestCase):
    def test_table(self):
        for name, required, models, want in CASES:
            with self.subTest(name):
                self.assertEqual(chk.missing_checks(required, {str(i): m for i, m in enumerate(models)}), want)

    def test_reported_checks(self):
        self.assertEqual(chk.reported_checks({"a": PR_WF, "b": TARGET_WF, "c": PUSH_WF}),
                         {"Format, validate", "Plan", "unnamed", "Lint PR title / *"})


class Main(unittest.TestCase):
    def test_repo_files_pass(self):
        workflows = sorted(str(p) for p in (ROOT / ".github/workflows").glob("*.yml"))
        self.assertEqual(run_main([str(ROOT / chk.DEFAULT_MAIN), *workflows])[0], 0)

    def test_unreported_check_exits_1(self):
        with tempfile.TemporaryDirectory() as d:
            tf = pathlib.Path(d, "main.tf")
            tf.write_text('locals {\n  p = { x = { required_status_checks = ["Nope"] } }\n}\n')
            code, out = run_main([str(tf), str(ROOT / ".github/workflows/terraform-pr.yml")])
        self.assertEqual(code, 1)
        self.assertIn("::error::", out)

    def test_unparsable_exits_2(self):
        self.assertEqual(run_main([str(here / "missing.tf")])[0], 2)
        self.assertEqual(run_main([str(ROOT / chk.DEFAULT_MAIN), str(here / "missing.yml")])[0], 2)


if __name__ == "__main__":
    unittest.main()
