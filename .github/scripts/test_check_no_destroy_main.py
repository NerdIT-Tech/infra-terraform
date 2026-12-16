#!/usr/bin/env python3
"""Tests for check-no-destroy.py's CLI. Run: python3 .github/scripts/test_check_no_destroy_main.py

The table tests for the rule are in test_check_no_destroy.py. These cover
what terraform-pr.yml and terraform-apply.yml rely on: the plan from stdin or
a file, the label lookup only when there is a destroy and a PR, the exit code,
and the `::error` annotation.
"""
import importlib.util
import io
import json
import pathlib
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from unittest import mock

here = pathlib.Path(__file__).parent
spec = importlib.util.spec_from_file_location("chk", here / "check-no-destroy.py")
chk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chk)

DELETE = {"resource_changes": [{"address": "a.github_repository.this", "type": "github_repository",
                                "change": {"actions": ["delete"]}}]}
UPDATE = {"resource_changes": [{"address": "a.github_repository.this", "type": "github_repository",
                                "change": {"actions": ["update"]}}]}


def run_main(argv, plan, labels=()):
    out = io.StringIO()
    lookup = mock.Mock(return_value=set(labels))
    with redirect_stdout(out), mock.patch.object(chk, "pr_labels", lookup), \
            mock.patch.dict("os.environ", {"GITHUB_REPOSITORY": "o/r"}), \
            mock.patch.object(sys, "stdin", io.StringIO(json.dumps(plan))):
        code = chk.main(argv)
    return code, out.getvalue(), lookup


class Main(unittest.TestCase):
    def test_table(self):
        # (case, argv, plan, PR labels, exit code, label lookup expected)
        cases = [
            ("no destroy, no PR", ["--plan", "-"], UPDATE, (), 0, False),
            ("no destroy skips the lookup", ["--plan", "-", "--pr", "7"], UPDATE, (), 0, False),
            ("destroy without a PR", ["--plan", "-", "--pr", ""], DELETE, (), 1, False),
            ("destroy, PR without label", ["--plan", "-", "--pr", "7"], DELETE, ("x",), 1, True),
            ("destroy, PR with label", ["--plan", "-", "--pr", "7"], DELETE, ("allow-destroy",), 0, True),
            ("custom label", ["--pr", "7", "--label", "ok"], DELETE, ("ok",), 0, True),
        ]
        for name, argv, plan, labels, want, looked_up in cases:
            with self.subTest(name):
                code, out, lookup = run_main(argv, plan, labels)
                self.assertEqual(code, want, out)
                self.assertEqual(lookup.called, looked_up)
                if looked_up:
                    lookup.assert_called_with("o/r", "7")

    def test_error_annotation_is_one_line(self):
        code, out, _ = run_main([], DELETE)
        self.assertEqual(code, 1)
        self.assertTrue(out.startswith("::error title=Repository destroy blocked::"))
        self.assertEqual(out.count("\n"), 1)
        self.assertIn("%0A", out)

    def test_plan_from_file(self):
        with tempfile.NamedTemporaryFile("w", suffix=".json") as f:
            json.dump(DELETE, f)
            f.flush()
            self.assertEqual(run_main(["--plan", f.name], {})[0], 1)


if __name__ == "__main__":
    unittest.main()
