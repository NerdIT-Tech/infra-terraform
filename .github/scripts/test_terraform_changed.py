#!/usr/bin/env python3
"""Table-style tests for terraform_changed.py. Run: python3 .github/scripts/test_terraform_changed.py"""
import importlib.util
import io
import pathlib
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout

here = pathlib.Path(__file__).parent
spec = importlib.util.spec_from_file_location("terraform_changed", here / "terraform_changed.py")
tc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tc)

ROOT = here.parent.parent
FILTER = ROOT / tc.FILTER_FILE
PLAN_COMMAND = ROOT / ".github/workflows/terraform-plan-command.yml"

# (pattern, path, expect match). Expected values come from picomatch 4 with
# {dot: true}, the matcher dorny/paths-filter uses.
GLOB_CASES = [
    ("**.tf", "main.tf", True),
    ("**.tf", "modules/x/y.tf", True),
    ("**.tf", ".github/a.tf", True),
    ("**.tf", "a/.hidden.tf", True),
    ("**.tf", "docs/main.tf.md", False),
    ("**.tf", "a.tf/b", False),
    ("*.tf", "main.tf", True),
    ("*.tf", ".x.tf", True),
    ("*.tf", "a/b.tf", False),
    ("src/**.tf", "src/b.tf", True),
    ("src/**.tf", "src/a/b.tf", False),  # `**` mid-pattern, not a whole segment, acts as `*`
    ("x**.tf", "xa.tf", True),
    ("x**.tf", "x/a.tf", False),
    ("a/**b", "a/x/b", False),
    ("**", "a/b", True),
    ("**", ".x", True),
    ("**/x", "x", True),
    ("**/x", "a/b/x", True),
    ("**/*.tf", "b.tf", True),
    ("**/*.tf", "a/b.tf", True),
    ("a/**", "a", True),
    ("a/**", "a/b/c", True),
    ("a/**/b", "a/b", True),
    ("a/**/b", "a/x/y/b", True),
    (".terraform.lock.hcl", ".terraform.lock.hcl", True),
    (".terraform.lock.hcl", "modules/.terraform.lock.hcl", False),
    ("a.b", "axb", False),  # `.` is literal
    ("**/**", "a/b", True),
    ("a/**/**", "a", True),
    ("**.tf/a", "x.tf/a", True),
    ("**.tf/a", "b/x.tf/a", False),  # the any-depth `**X` rule is for one-segment patterns
]

UNSUPPORTED = ["a?.tf", "[ab].tf", "{a,b}.tf", "!a.tf", "/a.tf", "a//b", "./a.tf", "a b", "",
               "*/**", "*.tf/**"]  # picomatch is inconsistent for the last two

# (changed files, expect Terraform-changing) against the real filter file.
PREDICATE_CASES = [
    (["main.tf"], True),
    (["modules/x/y.tf"], True),
    ([".terraform.lock.hcl"], True),
    ([".tflint.hcl"], True),
    ([".github/workflows/terraform-apply.yml"], False),
    ([".github/workflows/terraform-pr.yml"], False),
    ([".github/workflows/terraform-plan-command.yml"], False),
    (["README.md", "docs/adr/0001.md"], False),
    (["docs/main.tf.md"], False),
    (["README.md", "a/b.tf"], True),
    ([], False),
]


def run_cli(argv, stdin_text):
    out, err = io.StringIO(), io.StringIO()
    with redirect_stdout(out), redirect_stderr(err):
        code = tc.main(argv, stdin=io.StringIO(stdin_text))
    return code, out.getvalue(), err.getvalue()


class GlobTests(unittest.TestCase):
    def test_glob_semantics(self):
        for pattern, path, want in GLOB_CASES:
            with self.subTest(pattern=pattern, path=path):
                self.assertEqual(bool(tc.glob_re(pattern).match(path)), want)

    def test_unsupported_syntax_raises(self):
        for pattern in UNSUPPORTED:
            with self.subTest(pattern=pattern):
                with self.assertRaises(ValueError):
                    tc.glob_re(pattern)


class FilterTests(unittest.TestCase):
    def test_real_filter_predicate(self):
        patterns = tc.load_patterns(FILTER)
        for files, want in PREDICATE_CASES:
            with self.subTest(files=files):
                self.assertEqual(tc.is_terraform_changing(files, patterns), want)

    def test_matches_returns_matching_paths_in_order(self):
        self.assertEqual(tc.matches(["README.md", "b.tf", "a.tf"], ["**.tf"]), ["b.tf", "a.tf"])

    def test_parse_filter_reads_only_its_key(self):
        text = "# c\nother:\n  - 'x'\nterraform:\n  - \"**.tf\"  # trailing\n  # comment\n  - a.hcl\nlast:\n  - y\n"
        self.assertEqual(tc.parse_filter(text), ["**.tf", "a.hcl"])

    def test_load_patterns_rejects_empty_and_unsupported(self):
        for text in ["other:\n  - a\n", "terraform:\n  - 'a?.tf'\n"]:
            with self.subTest(text=text), tempfile.NamedTemporaryFile("w", suffix=".yml") as f:
                f.write(text)
                f.flush()
                with self.assertRaises(ValueError):
                    tc.load_patterns(f.name)


class CliTests(unittest.TestCase):
    def test_prints_true_or_false(self):
        self.assertEqual(run_cli([str(FILTER)], "README.md\nmodules/x/main.tf\n")[:2], (0, "true\n"))
        self.assertEqual(run_cli([str(FILTER)], "README.md\n\n")[:2], (0, "false\n"))
        self.assertEqual(run_cli([str(FILTER)], "")[:2], (0, "false\n"))

    def test_bad_filter_exits_2(self):
        code, out, err = run_cli([str(here / "missing.yml")], "main.tf\n")
        self.assertEqual((code, out), (2, ""))
        self.assertIn("::error::", err)


class PlanCommandTests(unittest.TestCase):
    """terraform-plan-command.yml must evaluate the filter through this module."""

    def test_sparse_checkout_and_call(self):
        text = PLAN_COMMAND.read_text()
        for needle in (tc.FILTER_FILE, ".github/scripts/terraform_changed.py",
                       "ref: ${{ github.event.repository.default_branch }}",
                       "persist-credentials: false",
                       "| python3 .github/scripts/terraform_changed.py"):
            with self.subTest(needle=needle):
                self.assertTrue(needle in text, f"{PLAN_COMMAND.name} lacks {needle!r}")


if __name__ == "__main__":
    unittest.main()
