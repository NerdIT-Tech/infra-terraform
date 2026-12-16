#!/usr/bin/env python3
"""Fail unless terraform-apply.yml's push paths are a subset of the PR predicate.

ADR-0002: every path that triggers an apply on merge must also be
in the predicate (.github/terraform-changed-filter.yml) that makes the PR
workflow run a real plan, or the apply has no reviewed tfplan to reuse.

The files are read through repo_contract.py, which reads the filter through
terraform_changed.py, the one reader of the predicate. This script holds only
the rule.

Usage: check-terraform-paths.py [FILTER_FILE APPLY_WORKFLOW]
Exits 0 when every apply path is covered, 1 when one isn't, and 2 when a file
can't be parsed.
"""
import sys

import repo_contract
import terraform_changed

DEFAULT_FILTER = terraform_changed.FILTER_FILE
DEFAULT_APPLY = ".github/workflows/terraform-apply.yml"


def apply_paths(wf):
    """The `on.push.paths` of a workflow model."""
    return wf["on"].get("push", {}).get("paths", [])


def covered(apply_path, filter_patterns):
    """Conservative subset test: identical pattern, or a literal path a filter pattern matches."""
    if apply_path in filter_patterns:
        return True
    if any(c in apply_path for c in "*?[{"):
        return False  # a glob is only accepted when listed verbatim
    return bool(terraform_changed.matches([apply_path], filter_patterns))


def uncovered(paths, filter_patterns):
    return [p for p in paths if not covered(p, filter_patterns)]


def main(argv):
    filt, apply_ = (argv + [DEFAULT_FILTER, DEFAULT_APPLY][len(argv):])[:2]
    try:
        patterns = repo_contract.filter_patterns(filt)
        paths = apply_paths(repo_contract.workflow(apply_))
        if not paths:
            raise repo_contract.ParseError(f"parsed 0 apply patterns from {apply_}")
    except repo_contract.ParseError as e:
        print(f"error: {e}; layout changed? update repo_contract.py", file=sys.stderr)
        return 2
    missing = uncovered(paths, patterns)
    if missing:
        print(f"::error::{apply_} triggers on paths the PR predicate {filt} does not "
              f"cover (ADR-0002): {missing}", file=sys.stderr)
        return 1
    print(f"ok: {len(paths)} apply paths covered by {len(patterns)} predicate patterns")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
