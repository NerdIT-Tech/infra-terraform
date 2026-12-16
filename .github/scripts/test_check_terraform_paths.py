#!/usr/bin/env python3
"""Table-style tests for check-terraform-paths.py. Run: python3 .github/scripts/test_check_terraform_paths.py"""
import importlib.util
import pathlib
import io
import sys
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
PREDICATE = chk.terraform_changed.load_patterns(ROOT / chk.DEFAULT_FILTER)

# (apply paths, expected uncovered)
SUBSET_CASES = [
    (["**.tf", ".terraform.lock.hcl"], []),
    (["**.tf", ".terraform.lock.hcl", ".github/workflows/terraform-apply.yml"], []),
    ([".tflint.hcl"], []),
    (["**.tfvars"], ["**.tfvars"]),
    (["**.tf", "scripts/x.sh"], ["scripts/x.sh"]),
    (["modules/a.tf"], []),
    (["**/*.tf"], ["**/*.tf"]),  # glob not listed verbatim: reject, fail safe
]


class Tests(unittest.TestCase):
    def test_subset(self):
        for apply_paths, want in SUBSET_CASES:
            with self.subTest(apply=apply_paths):
                self.assertEqual(chk.uncovered(apply_paths, PREDICATE), want)

    def test_repo_files_parse_and_pass(self):
        apply_ = chk.parse_apply_paths((ROOT / chk.DEFAULT_APPLY).read_text())
        self.assertTrue(PREDICATE and apply_)
        self.assertEqual(chk.uncovered(apply_, PREDICATE), [])

    def test_parse_apply_paths_ignores_other_keys(self):
        text = "on:\n  push:\n    branches: [main]\n    paths:\n      - \"a.tf\"\n      - b # c\n  workflow_dispatch: {}\n"
        self.assertEqual(chk.parse_apply_paths(text), ["a.tf", "b"])

    def test_main_exit_codes(self):
        with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self._main_exit_codes()

    def _main_exit_codes(self):
        self.assertEqual(chk.main([str(ROOT / chk.DEFAULT_FILTER), str(ROOT / chk.DEFAULT_APPLY)]), 0)
        self.assertEqual(chk.main([str(here / "missing.yml"), str(ROOT / chk.DEFAULT_APPLY)]), 2)


if __name__ == "__main__":
    unittest.main()
