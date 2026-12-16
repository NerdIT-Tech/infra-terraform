#!/usr/bin/env python3
"""Fail if a Terraform plan deletes a GitHub repository without opt-in.

ADR-0006 / issue #136: `prevent_destroy` is a lifecycle rule inside the
resource's own configuration, so it vanishes when a repository's entry in
`local.repositories` (repositories.tf) is removed or renamed -- the plan then shows a plain destroy. This reads
`terraform show -json <plan>` and fails when any protected resource has a
`delete` action (a replacement counts: it lists `delete` too), unless the pull
request carries the opt-in label. The label is read live from the API, not
from the event payload, so adding it and re-running the job works.

Usage: terraform show -json tfplan | check-no-destroy.py --plan - [--pr N]
Needs `gh` and GH_TOKEN/GITHUB_REPOSITORY only when --pr is given.
"""
import argparse
import json
import subprocess
import sys

PROTECTED_TYPES = {"github_repository"}
DEFAULT_LABEL = "allow-destroy"


def destroyed(plan):
    """Addresses of protected resources the plan deletes (or replaces)."""
    return sorted(
        rc["address"]
        for rc in plan.get("resource_changes") or []
        if rc.get("type") in PROTECTED_TYPES
        and "delete" in (rc.get("change") or {}).get("actions", [])
    )


def pr_labels(repo, pr):
    out = subprocess.run(
        ["gh", "api", f"repos/{repo}/issues/{pr}/labels", "--jq", ".[].name"],
        check=True, capture_output=True, text=True,
    ).stdout
    return set(out.split())


def evaluate(plan, labels, label=DEFAULT_LABEL):
    """Return (exit_code, message)."""
    doomed = destroyed(plan)
    if not doomed:
        return 0, "No repository destroys in the plan."
    listing = "\n".join(f"  - {a}" for a in doomed)
    if label in labels:
        return 0, f"Repository destroys approved by the '{label}' label:\n{listing}"
    return 1, (
        f"The plan deletes GitHub repositories:\n{listing}\n"
        "If a repository entry was removed or renamed by accident, restore it (or add a "
        "moved {} block). If the deletion is intended, add the "
        f"'{label}' label to the pull request and re-run this job."
    )


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--plan", default="-", help="plan JSON file, or - for stdin")
    ap.add_argument("--pr", default="", help="pull request number; empty means no opt-in is possible")
    ap.add_argument("--label", default=DEFAULT_LABEL)
    args = ap.parse_args(argv)

    if args.plan == "-":
        raw = sys.stdin.read()
    else:
        with open(args.plan) as f:
            raw = f.read()
    plan = json.loads(raw)

    labels = set()
    if args.pr and destroyed(plan):
        import os
        labels = pr_labels(os.environ["GITHUB_REPOSITORY"], args.pr)

    code, msg = evaluate(plan, labels, args.label)
    print(msg if code == 0 else f"::error title=Repository destroy blocked::{msg}".replace("\n", "%0A"))
    return code


if __name__ == "__main__":
    sys.exit(main())
