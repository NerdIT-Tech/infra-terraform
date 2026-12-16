#!/usr/bin/env python3
"""Fail unless terraform-apply.yml's push paths are a subset of the PR predicate.

ADR-0002: every path that triggers an apply on merge must also be
in the predicate (.github/terraform-changed-filter.yml) that makes the PR
workflow run a real plan, or the apply has no reviewed tfplan to reuse.

The filter file and its glob model come from terraform_changed.py, the one
reader of the predicate. terraform-apply.yml is read here with a small
purpose-built parser, so the runner needs no PyYAML.

Usage: check-terraform-paths.py [FILTER_FILE APPLY_WORKFLOW]
"""
import pathlib
import sys

import terraform_changed

DEFAULT_FILTER = terraform_changed.FILTER_FILE
DEFAULT_APPLY = ".github/workflows/terraform-apply.yml"


def _unquote(s):
    s = s.strip()
    if len(s) >= 2 and s[0] == s[-1] and s[0] in "\"'":
        return s[1:-1]
    return s


def parse_apply_paths(text):
    """List items under `on.push.paths` of terraform-apply.yml."""
    out, state = [], 0  # 0 seeking push, 1 in push, 2 in paths
    for raw in text.splitlines():
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        indent = len(raw) - len(raw.lstrip())
        line = raw.strip()
        if state == 0 and indent == 2 and line == "push:":
            state = 1
        elif state >= 1 and indent <= 2 and line != "push:":
            break  # left the push mapping
        elif state == 1 and indent == 4 and line == "paths:":
            state = 2
        elif state == 2 and indent == 4:
            state = 1  # sibling key after paths
        elif state == 2 and line.startswith("- "):
            out.append(_unquote(line[2:].split(" #")[0]))
    return out


def covered(apply_path, filter_patterns):
    """Conservative subset test: identical pattern, or a literal path a filter pattern matches."""
    if apply_path in filter_patterns:
        return True
    if any(c in apply_path for c in "*?[{"):
        return False  # a glob is only accepted when listed verbatim
    return bool(terraform_changed.matches([apply_path], filter_patterns))


def uncovered(apply_paths, filter_patterns):
    return [p for p in apply_paths if not covered(p, filter_patterns)]


def main(argv):
    filt, apply_ = (argv + [DEFAULT_FILTER, DEFAULT_APPLY][len(argv):])[:2]
    try:
        patterns = terraform_changed.load_patterns(filt)
    except (OSError, ValueError) as e:
        print(f"error: {e}", file=sys.stderr)
        return 2
    apply_paths = parse_apply_paths(pathlib.Path(apply_).read_text())
    if not apply_paths:
        print(f"error: parsed 0 apply patterns from {apply_}; "
              "layout changed? update the parser", file=sys.stderr)
        return 2
    missing = uncovered(apply_paths, patterns)
    if missing:
        print(f"::error::{apply_} triggers on paths the PR predicate {filt} does not "
              f"cover (ADR-0002): {missing}", file=sys.stderr)
        return 1
    print(f"ok: {len(apply_paths)} apply paths covered by {len(patterns)} predicate patterns")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
