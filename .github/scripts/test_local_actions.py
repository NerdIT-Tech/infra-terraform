#!/usr/bin/env python3
"""Checks local composite actions for metadata the Actions runner rejects.

The runner evaluates `${{ }}` in an action's metadata, descriptions
included, while it loads the action, and a description can only use the
contexts available there. A description that shows a caller's expression,
such as the `toJSON(vars)` a caller passes, fails the whole job with
"Unrecognized named-value". Run: python3 .github/scripts/test_local_actions.py
"""
import importlib.util
import pathlib
import unittest

here = pathlib.Path(__file__).parent
spec = importlib.util.spec_from_file_location("repo_contract", here / "repo_contract.py")
rc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rc)

ROOT = here.parent.parent


def descriptions(meta):
    """Yields (where, text) for the action's, inputs' and outputs' descriptions."""
    if isinstance(meta.get("description"), str):
        yield "description", meta["description"]
    for section in ("inputs", "outputs"):
        for name, spec_ in (meta.get(section) or {}).items():
            if isinstance(spec_, dict) and isinstance(spec_.get("description"), str):
                yield f"{section}.{name}.description", spec_["description"]


def expression_problems(meta):
    return [where for where, text in descriptions(meta) if "${{" in text]


class LocalActionDescriptions(unittest.TestCase):
    def test_rule_flags_an_expression_in_a_description(self):
        meta = rc.parse_yaml(
            "inputs:\n  vars:\n    description: >-\n      Pass `${{ toJSON(vars) }}`.\n"
        )
        self.assertEqual(expression_problems(meta), ["inputs.vars.description"])

    def test_rule_allows_plain_descriptions(self):
        meta = rc.parse_yaml("description: Sets up a job.\noutputs:\n  v:\n    description: A version.\n")
        self.assertEqual(expression_problems(meta), [])

    def test_repo_actions_have_no_expressions_in_descriptions(self):
        paths = sorted((ROOT / ".github" / "actions").glob("*/action.y*ml"))
        self.assertTrue(paths, "no local actions found")
        for path in paths:
            with self.subTest(action=str(path.relative_to(ROOT))):
                meta = rc.parse_yaml(path.read_text())
                self.assertEqual(expression_problems(meta), [])


if __name__ == "__main__":
    unittest.main()
