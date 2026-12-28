#!/usr/bin/env python3
"""Table-style tests for check-terraform-paths.py. Run: python3 .github/scripts/test_check_terraform_paths.py"""
import importlib.util
import io
import pathlib
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout

here = pathlib.Path(__file__).parent
sys.path.insert(0, str(here))
spec = importlib.util.spec_from_file_location("chk", here / "check-terraform-paths.py")
chk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chk)

ROOT = here.parent.parent
# The real predicate, not a copy: these cases break when the filter changes
# in a way that would change which apply paths it covers.
PREDICATE = chk.repo_contract.filter_patterns(ROOT / chk.DEFAULT_FILTER)

# (apply paths, expected uncovered)
SUBSET_CASES = [
    (["**.tf", ".terraform.lock.hcl"], []),
    (["**.tf", ".terraform.lock.hcl", ".github/workflows/terraform-apply.yml"],
     [".github/workflows/terraform-apply.yml"]),  # an apply trigger with no plan
    ([".tflint.hcl"], []),
    (["**.tfvars"], ["**.tfvars"]),
    (["**.tf", "scripts/x.sh"], ["scripts/x.sh"]),
    (["modules/a.tf"], []),
    (["**/*.tf"], ["**/*.tf"]),  # glob not listed verbatim: reject, fail safe
]


def run_main(argv):
    out, err = io.StringIO(), io.StringIO()
    with redirect_stdout(out), redirect_stderr(err):
        code = chk.main(argv)
    return code, out.getvalue() + err.getvalue()


class Rules(unittest.TestCase):
    def test_subset(self):
        for apply_paths, want in SUBSET_CASES:
            with self.subTest(apply=apply_paths):
                self.assertEqual(chk.uncovered(apply_paths, PREDICATE), want)

    def test_apply_paths_reads_push_paths_only(self):
        model = {"on": {"push": {"branches": ["main"], "paths": ["a.tf"]},
                        "pull_request": {"paths": ["b.tf"]}}, "jobs": {}}
        self.assertEqual(chk.apply_paths(model), ["a.tf"])
        self.assertEqual(chk.apply_paths({"on": {"workflow_dispatch": {}}, "jobs": {}}), [])


class Main(unittest.TestCase):
    def test_repo_files_pass(self):
        self.assertEqual(run_main([str(ROOT / chk.DEFAULT_FILTER), str(ROOT / chk.DEFAULT_APPLY)])[0], 0)

    def test_uncovered_path_exits_1(self):
        text = (ROOT / chk.DEFAULT_APPLY).read_text().replace(
            '      - ".terraform.lock.hcl"\n', '      - ".terraform.lock.hcl"\n      - "scripts/x.sh"\n')
        with tempfile.NamedTemporaryFile("w", suffix=".yml") as f:
            f.write(text)
            f.flush()
            code, out = run_main([str(ROOT / chk.DEFAULT_FILTER), f.name])
        self.assertEqual(code, 1)
        self.assertIn("scripts/x.sh", out)

    def test_unparsable_exits_2(self):
        self.assertEqual(run_main([str(here / "missing.yml"), str(ROOT / chk.DEFAULT_APPLY)])[0], 2)
        self.assertEqual(run_main([str(ROOT / chk.DEFAULT_FILTER), str(here / "missing.yml")])[0], 2)


if __name__ == "__main__":
    unittest.main()
