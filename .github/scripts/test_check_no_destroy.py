#!/usr/bin/env python3
"""Table-style tests for check-no-destroy.py. Run: python3 .github/scripts/test_check_no_destroy.py"""
import importlib.util
import pathlib
import unittest

here = pathlib.Path(__file__).parent
spec = importlib.util.spec_from_file_location("chk", here / "check-no-destroy.py")
chk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chk)


def plan(*changes):
    return {"resource_changes": [
        {"address": a, "type": t, "change": {"actions": acts}} for a, t, acts in changes
    ]}


REPO = 'module.repository["gitops"].github_repository.this'


class DestroyGate(unittest.TestCase):
    def test_table(self):
        cases = [
            ("empty plan", {}, set(), 0),
            ("no resource_changes key", {"format_version": "1.2"}, set(), 0),
            ("update only", plan((REPO, "github_repository", ["update"])), set(), 0),
            ("create only", plan((REPO, "github_repository", ["create"])), set(), 0),
            ("no-op", plan((REPO, "github_repository", ["no-op"])), set(), 0),
            ("repo deleted", plan((REPO, "github_repository", ["delete"])), set(), 1),
            ("repo replaced (delete+create)", plan((REPO, "github_repository", ["delete", "create"])), set(), 1),
            ("repo replaced (create+delete)", plan((REPO, "github_repository", ["create", "delete"])), set(), 1),
            ("repo deleted, label present", plan((REPO, "github_repository", ["delete"])), {"allow-destroy"}, 0),
            ("repo deleted, other label", plan((REPO, "github_repository", ["delete"])), {"terraform"}, 1),
            ("non-repo delete is not gated", plan(("aws_iam_role.x", "aws_iam_role", ["delete"])), set(), 0),
            ("ruleset delete is not gated", plan(("m.github_repository_ruleset.default[0]", "github_repository_ruleset", ["delete"])), set(), 0),
        ]
        for name, p, labels, want in cases:
            with self.subTest(name):
                self.assertEqual(chk.evaluate(p, labels)[0], want)

    def test_message_names_every_repo_sorted(self):
        p = plan(("b.github_repository.this", "github_repository", ["delete"]),
                 ("a.github_repository.this", "github_repository", ["delete"]))
        self.assertEqual(chk.destroyed(p), ["a.github_repository.this", "b.github_repository.this"])
        msg = chk.evaluate(p, set())[1]
        self.assertIn("a.github_repository.this", msg)
        self.assertIn("allow-destroy", msg)


if __name__ == "__main__":
    unittest.main()
