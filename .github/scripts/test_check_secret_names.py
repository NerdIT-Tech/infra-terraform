#!/usr/bin/env python3
"""Table-style tests for check-secret-names.py. Run: python3 .github/scripts/test_check_secret_names.py"""
import importlib.util
import json
import pathlib
import tempfile
import unittest
from unittest import mock

here = pathlib.Path(__file__).parent
spec = importlib.util.spec_from_file_location("check_secret_names", here / "check-secret-names.py")
chk = spec.loader.load_module()


def plan(value, key="expected_secret_names"):
    return {"planned_values": {"outputs": {key: {"sensitive": False, "value": value}}}}


class Compare(unittest.TestCase):
    def test_table(self):
        exp = {"gitops": ["A", "B"], "adr": [], "gone": ["X"]}
        cases = [
            ("all match", exp, {"gitops": ["B", "A"], "adr": []}, 0),
            ("no live repos", exp, {}, 0),
            ("missing secret", exp, {"gitops": ["A"], "adr": []}, 1),
            ("unexpected secret", exp, {"gitops": ["A", "B", "C"], "adr": []}, 1),
            ("managed repo declared empty has one", exp, {"adr": ["T"]}, 1),
            ("unlisted repo without secrets", exp, {"other": []}, 0),
            ("unlisted repo with secrets", exp, {"other": ["T"]}, 1),
            ("expected repo not live is ignored", exp, {"adr": []}, 0),
            ("empty expected map, live secrets", {}, {"gitops": ["A"]}, 1),
            ("duplicates in live are ignored", exp, {"gitops": ["A", "B", "A"]}, 0),
        ]
        for name, e, live, want in cases:
            with self.subTest(name):
                self.assertEqual(chk.compare(e, live)[0], want)

    def test_message_lists_differences(self):
        code, lines = chk.compare({"gitops": ["A", "B"]}, {"gitops": ["B", "C"], "other": ["T"]})
        self.assertEqual(code, 1)
        self.assertEqual(lines, [
            "::error::secret names differ for gitops",
            "- missing: A",
            "+ unexpected: C",
            "::error::secret names differ for other (no entry in expected_secret_names: expected none)",
            "+ unexpected: T",
        ])


class ExpectedFromPlan(unittest.TestCase):
    def test_reads_and_sorts(self):
        self.assertEqual(chk.expected_from_plan(plan({"r": ["B", "A"], "s": []})), {"r": ["A", "B"], "s": []})

    def test_invalid(self):
        cases = [
            ("no planned_values", {}),
            ("no outputs", {"planned_values": {}}),
            ("other output only", plan({}, key="state_bucket")),
            ("unknown value (no value key)", {"planned_values": {"outputs": {"expected_secret_names": {"sensitive": False}}}}),
            ("not a map", plan(["A"])),
            ("map of strings", plan({"r": "A"})),
        ]
        for name, p in cases:
            with self.subTest(name):
                with self.assertRaises(chk.PlanError):
                    chk.expected_from_plan(p)


class Main(unittest.TestCase):
    def run_main(self, plan_obj, live):
        with tempfile.TemporaryDirectory() as d:
            p = pathlib.Path(d, "plan.json")
            l = pathlib.Path(d, "live.json")
            p.write_text(plan_obj if isinstance(plan_obj, str) else json.dumps(plan_obj))
            l.write_text(json.dumps(live))
            with mock.patch("sys.stdout"):
                return chk.main(["--plan", str(p), "--live", str(l)])

    def test_exit_codes(self):
        cases = [
            ("match", plan({"r": ["A"]}), {"r": ["A"]}, 0),
            ("drift", plan({"r": ["A"]}), {"r": []}, 1),
            ("output missing", {}, {"r": []}, 2),
            ("not JSON", "plan failed", {"r": []}, 2),
        ]
        for name, p, live, want in cases:
            with self.subTest(name):
                self.assertEqual(self.run_main(p, live), want)

    def test_fetch_live_uses_gh(self):
        calls = []

        def fake(args, **kw):
            calls.append(args)
            out = "a\nb\n" if args[1] == "repo" else "S1\n"
            return mock.Mock(stdout=out)

        with mock.patch.object(chk.subprocess, "run", side_effect=fake):
            self.assertEqual(chk.fetch_live("org"), {"a": ["S1"], "b": ["S1"]})
        self.assertIn("--no-archived", calls[0])
        self.assertEqual(calls[1][:3], ["gh", "api", "repos/org/a/actions/secrets"])


if __name__ == "__main__":
    unittest.main()
