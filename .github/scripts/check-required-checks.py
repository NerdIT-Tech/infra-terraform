#!/usr/bin/env python3
"""Fail if a profile's required status check has no matching workflow job name.

ADR-0002 / ADR-0005: modules/github-repository/main.tf lists required status
checks as bare strings ("Plan", "Lint PR title / Lint PR title"). A check
name is the `name:` of a job (or its id when it has no name) in a workflow that
runs on pull_request / pull_request_target. A job that calls a reusable
workflow (`uses:`) reports as "<caller name> / <called job name>" instead; the
called workflow lives elsewhere, so only the "<caller name> / " prefix is
checked. Rename the job without updating the profile and the required check
never reports, blocking every PR. This catches that offline.

The files are read through repo_contract.py; this script holds only the rule.

Usage: check-required-checks.py [MODULE_MAIN_TF WORKFLOW_FILE...]
Exits 0 when every required check is reported, 1 when one isn't, and 2 when a
file can't be parsed.
"""
import glob
import sys

import repo_contract

DEFAULT_MAIN = "modules/github-repository/main.tf"
DEFAULT_WORKFLOWS = ".github/workflows/*.yml"
PR_EVENTS = ("pull_request", "pull_request_target")


def reported_checks(workflows):
    """Check names the pull-request workflows report.

    A reusable-workflow call yields "<name> / *": its check names end with
    the called workflow's job names, which aren't visible offline.
    """
    out = set()
    for wf in workflows.values():
        if any(e in wf["on"] for e in PR_EVENTS):
            out.update(j["check_name"] + (" / *" if j["uses"] else "") for j in wf["jobs"].values())
    return out


def _reports(check, name):
    if name.endswith(" / *"):
        prefix = name[:-1]
        return check.startswith(prefix) and len(check) > len(prefix)
    return check == name


def missing_checks(required, workflows):
    """Required checks that no pull-request workflow job reports, sorted."""
    reported = reported_checks(workflows)
    return sorted(set(c for c in required if not any(_reports(c, n) for n in reported)))


def main(argv):
    main_tf = argv[0] if argv else DEFAULT_MAIN
    wf_files = argv[1:] or sorted(glob.glob(DEFAULT_WORKFLOWS))
    try:
        required = [c for checks in repo_contract.required_status_checks(main_tf).values() for c in checks]
        workflows = repo_contract.workflows(wf_files)
        if not required or not workflows:
            raise repo_contract.ParseError(
                f"parsed {len(required)} required checks from {main_tf} and {len(workflows)} workflows")
    except repo_contract.ParseError as e:
        print(f"error: {e}; layout changed? update repo_contract.py", file=sys.stderr)
        return 2
    missing = missing_checks(required, workflows)
    if missing:
        print(f"::error::{main_tf} requires status checks that no pull_request workflow "
              f"job reports (ADR-0002): {missing}", file=sys.stderr)
        return 1
    print(f"ok: {len(set(required))} required checks all match a workflow job name")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
