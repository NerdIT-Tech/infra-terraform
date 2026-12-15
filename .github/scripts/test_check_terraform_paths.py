#!/usr/bin/env python3
"""Table-style tests for check-terraform-paths.py. Run: python3 .github/scripts/test_check_terraform_paths.py"""
import importlib.util
import pathlib
import unittest

here = pathlib.Path(__file__).parent
spec = importlib.util.spec_from_file_location("chk", here / "check-terraform-paths.py")
chk = spec.loader.load_module()

PREDICATE = ["**.tf", ".terraform.lock.hcl", ".tflint.hcl", ".github/workflows/terraform-apply.yml"]

# (changed files, expect terraform-changing)
PREDICATE_CASES = [
    (["main.tf"], True),
    (["modules/x/y.tf"], True),
    ([".terraform.lock.hcl"], True),
    ([".tflint.hcl"], True),
    ([".github/workflows/terraform-apply.yml"], True),
    ([".github/workflows/terraform-pr.yml"], False),
    (["README.md", "docs/adr/0001.md"], False),
    (["docs/main.tf.md"], False),
    (["README.md", "a/b.tf"], True),
    ([], False),
]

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
    def test_predicate(self):
        for files, want in PREDICATE_CASES:
            with self.subTest(files=files):
                self.assertEqual(chk.predicate(files, PREDICATE), want)

    def test_subset(self):
        for apply_paths, want in SUBSET_CASES:
            with self.subTest(apply=apply_paths):
                self.assertEqual(chk.uncovered(apply_paths, PREDICATE), want)

    def test_repo_files_parse_and_pass(self):
        root = here.parent.parent
        filt = chk.parse_filter((root / chk.DEFAULT_FILTER).read_text())
        apply_ = chk.parse_apply_paths((root / chk.DEFAULT_APPLY).read_text())
        self.assertTrue(filt and apply_)
        self.assertEqual(chk.uncovered(apply_, filt), [])

    def test_parse_apply_paths_ignores_other_keys(self):
        text = "on:\n  push:\n    branches: [main]\n    paths:\n      - \"a.tf\"\n      - b # c\n  workflow_dispatch: {}\n"
        self.assertEqual(chk.parse_apply_paths(text), ["a.tf", "b"])


if __name__ == "__main__":
    unittest.main()
