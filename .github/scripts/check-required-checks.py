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

Stdlib only; the inputs have a fixed shape, so small parsers are used.

Usage: check-required-checks.py [MODULE_MAIN_TF WORKFLOW_FILE...]
"""
import glob
import re
import sys

DEFAULT_MAIN = "modules/github-repository/main.tf"
DEFAULT_WORKFLOWS = ".github/workflows/*.yml"


def _unquote(s):
    s = s.split(" #")[0].strip()
    if len(s) >= 2 and s[0] == s[-1] and s[0] in "\"'":
        return s[1:-1]
    return s


def parse_required_checks(text):
    """All strings in every `required_status_checks = [...]` list."""
    out = []
    for m in re.finditer(r"required_status_checks\s*=\s*\[([^\]]*)\]", text):
        out += re.findall(r'"([^"]+)"', m.group(1))
    return out


def runs_on_pr(text):
    return re.search(r"^  pull_request(_target)?:", text, re.M) is not None


def parse_job_names(text):
    """Check names reported by jobs: `name:` if set, else the job id.

    A reusable-workflow call (`uses:`) yields "<name> / *": its check names
    end with the called workflow's job names, which aren't visible offline.
    """
    names, in_jobs, job = [], False, None
    for raw in text.splitlines():
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        indent = len(raw) - len(raw.lstrip())
        line = raw.strip()
        if indent == 0:
            in_jobs = line == "jobs:"
            job = None
        elif in_jobs and indent == 2 and line.endswith(":"):
            job = {"id": line[:-1], "named": False}
            names.append(job)
        elif in_jobs and job and indent == 4 and line.startswith("name:"):
            job["name"] = _unquote(line[5:])
            job["named"] = True
        elif in_jobs and job and indent == 4 and line.startswith("uses:"):
            job["reusable"] = True
    return [j.get("name", j["id"]) + (" / *" if j.get("reusable") else "") for j in names]


def _reports(check, name):
    if name.endswith(" / *"):
        prefix = name[:-1]
        return check.startswith(prefix) and len(check) > len(prefix)
    return check == name


def missing_checks(required, workflow_texts):
    reported = set()
    for text in workflow_texts:
        if runs_on_pr(text):
            reported.update(parse_job_names(text))
    return sorted(set(c for c in required if not any(_reports(c, n) for n in reported)))


def main(argv):
    main_tf = argv[0] if argv else DEFAULT_MAIN
    wf_files = argv[1:] or sorted(glob.glob(DEFAULT_WORKFLOWS))
    required = parse_required_checks(open(main_tf).read())
    texts = [open(f).read() for f in wf_files]
    if not required or not texts:
        print(f"error: parsed {len(required)} required checks from {main_tf} and "
              f"{len(texts)} workflows; layout changed? update the parser", file=sys.stderr)
        return 2
    missing = missing_checks(required, texts)
    if missing:
        print(f"::error::{main_tf} requires status checks that no pull_request workflow "
              f"job reports (ADR-0002): {missing}", file=sys.stderr)
        return 1
    print(f"ok: {len(set(required))} required checks all match a workflow job name")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
