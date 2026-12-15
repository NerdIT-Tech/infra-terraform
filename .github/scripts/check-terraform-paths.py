#!/usr/bin/env python3
"""Fail unless terraform-apply.yml's push paths are a subset of the PR predicate.

ADR-0015 / ADR-0037: every path that triggers an apply on merge must also be
in the predicate (.github/terraform-changed-filter.yml) that makes the PR
workflow run a real plan, or the apply has no reviewed tfplan to reuse.

Stdlib only: the two inputs have a fixed, simple shape, so they are read with
small purpose-built parsers instead of requiring PyYAML on the runner.

Usage: check-terraform-paths.py [FILTER_FILE APPLY_WORKFLOW]
"""
import re
import sys

DEFAULT_FILTER = ".github/terraform-changed-filter.yml"
DEFAULT_APPLY = ".github/workflows/terraform-apply.yml"


def _unquote(s):
    s = s.strip()
    if len(s) >= 2 and s[0] == s[-1] and s[0] in "\"'":
        return s[1:-1]
    return s


def parse_filter(text):
    """List items under the `terraform:` key of the paths-filter file."""
    out, inside = [], False
    for raw in text.splitlines():
        line = raw.split(" #")[0].rstrip() if not raw.lstrip().startswith("#") else ""
        if not line.strip():
            continue
        if re.match(r"^terraform:\s*$", line):
            inside = True
        elif re.match(r"^\S", line):
            inside = False
        elif inside and line.lstrip().startswith("- "):
            out.append(_unquote(line.lstrip()[2:]))
    return out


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


def glob_re(pattern):
    """paths-filter (picomatch) subset: `**` any chars, `*` within a segment."""
    rx, i = "", 0
    while i < len(pattern):
        if pattern.startswith("**/", i):
            rx += "(?:.*/)?"
            i += 3
        elif pattern.startswith("**", i):
            rx += ".*"
            i += 2
        elif pattern[i] == "*":
            rx += "[^/]*"
            i += 1
        else:
            rx += re.escape(pattern[i])
            i += 1
    return re.compile("^" + rx + "$")


def covered(apply_path, filter_patterns):
    """Conservative subset test: identical pattern, or a literal path a filter pattern matches."""
    if apply_path in filter_patterns:
        return True
    if any(c in apply_path for c in "*?[{"):
        return False  # a glob is only accepted when listed verbatim
    return any(glob_re(p).match(apply_path) for p in filter_patterns)


def uncovered(apply_paths, filter_patterns):
    return [p for p in apply_paths if not covered(p, filter_patterns)]


def predicate(changed_files, filter_patterns):
    """Local model of the paths-filter output: does any changed file match?"""
    return any(glob_re(p).match(f) for f in changed_files for p in filter_patterns)


def main(argv):
    filt, apply_ = (argv + [DEFAULT_FILTER, DEFAULT_APPLY][len(argv):])[:2]
    patterns = parse_filter(open(filt).read())
    apply_paths = parse_apply_paths(open(apply_).read())
    if not patterns or not apply_paths:
        print(f"error: parsed {len(patterns)} filter and {len(apply_paths)} apply patterns; "
              "layout changed? update the parser", file=sys.stderr)
        return 2
    missing = uncovered(apply_paths, patterns)
    if missing:
        print(f"::error::{apply_} triggers on paths the PR predicate {filt} does not "
              f"cover (ADR-0015/0037): {missing}", file=sys.stderr)
        return 1
    print(f"ok: {len(apply_paths)} apply paths covered by {len(patterns)} predicate patterns")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
