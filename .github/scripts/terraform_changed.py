#!/usr/bin/env python3
"""Answer "does this PR change Terraform?" from .github/terraform-changed-filter.yml.

This module is the one reader of that predicate (ADR-0002). dorny/paths-filter
reads the file in terraform-pr.yml. Everything else that needs the answer
imports this module or runs it as a script:

- terraform-plan-command.yml pipes a PR's changed files into it to decide
  whether `/plan` may take the plan lock (ADR-0010).
- repo_contract.py, the model the guard scripts read, gets the filter's
  patterns from it. check-terraform-paths.py uses those and matches() to
  check that terraform-apply.yml's push paths stay inside the predicate.

The glob model follows picomatch with `dot: true`, which is what
dorny/paths-filter uses, for a small syntax subset: literal characters, `*`
within a path segment, `**` as a whole segment, and a one-segment pattern that
starts with `**` (`**.tf` matches `.tf` files at any depth). Any other syntax
raises ValueError, so a filter this model can't evaluate fails closed instead
of drifting from paths-filter.

Stdlib only, so the runner needs no PyYAML.

Usage: terraform_changed.py [FILTER_FILE] < changed-paths
  Reads one path per line on stdin. Prints `true` when any path matches the
  filter and `false` otherwise, and exits 0. Exits 2 when the filter can't
  be read or uses syntax this model doesn't support.
"""
import re
import sys

FILTER_FILE = ".github/terraform-changed-filter.yml"
FILTER_KEY = "terraform"

# Characters a supported pattern may contain. Everything else (`?`, `[`, `{`,
# `!`, extglobs, change-type maps) is out of scope for this model.
_SUPPORTED = re.compile(r"^[A-Za-z0-9._/*-]+$")


def _unquote(s):
    s = s.strip()
    if len(s) >= 2 and s[0] == s[-1] and s[0] in "\"'":
        return s[1:-1]
    return s


def parse_filter(text, key=FILTER_KEY):
    """Return the list items under the top-level `key:` of a paths-filter file."""
    out, inside = [], False
    for raw in text.splitlines():
        line = raw.split(" #")[0].rstrip() if not raw.lstrip().startswith("#") else ""
        if not line.strip():
            continue
        if re.match(rf"^{re.escape(key)}:\s*$", line):
            inside = True
        elif re.match(r"^\S", line):
            inside = False
        elif inside and line.lstrip().startswith("- "):
            out.append(_unquote(line.lstrip()[2:]))
    return out


def _segment_re(seg):
    """Regex for one non-globstar segment: each run of `*` stays inside it."""
    return "".join("[^/]*" if part.startswith("*") else re.escape(part)
                   for part in re.split(r"(\*+)", seg))


def glob_re(pattern):
    """Compile one filter pattern to a regex that matches whole paths.

    Raises ValueError for syntax outside the supported subset.
    """
    if not _SUPPORTED.match(pattern):
        raise ValueError(f"unsupported glob syntax in {pattern!r}")
    segs = pattern.split("/")
    if any(s in ("", ".", "..") for s in segs):
        raise ValueError(f"empty, '.', or '..' path segment in {pattern!r}")
    # Consecutive `**` segments mean the same as one.
    segs = [s for i, s in enumerate(segs) if not (s == "**" and i and segs[i - 1] == "**")]
    if len(segs) == 1 and segs[0].startswith("**"):
        # A one-segment pattern that starts with `**` matches at any depth
        # (`**.tf`, `**`); elsewhere a `**` inside a segment acts as `*`.
        return re.compile("^(?:.*/)?" + _segment_re(segs[0]) + "$")
    rx = ""
    for i, seg in enumerate(segs):
        last = i == len(segs) - 1
        if seg == "**" and last and "*" in segs[i - 1]:
            # picomatch is inconsistent here (`*.tf/**` matches `main.tf`,
            # `*/**` doesn't match `a`), so don't guess.
            raise ValueError(f"wildcard segment before a trailing `**` in {pattern!r}")
        if seg == "**" and last:
            rx = rx[:-1] + "(?:/.*)?"  # a literal `a/**` also matches `a` itself
        elif seg == "**":
            rx += "(?:.*/)?"
        else:
            rx += _segment_re(seg) + ("" if last else "/")
    return re.compile("^" + rx + "$")


def load_patterns(path=FILTER_FILE):
    """Read the filter file and return its patterns.

    Raises OSError when the file can't be read, and ValueError when it holds
    no patterns or a pattern this model can't evaluate.
    """
    with open(path) as f:
        patterns = parse_filter(f.read())
    if not patterns:
        raise ValueError(f"no `{FILTER_KEY}:` patterns in {path}; layout changed? update the parser")
    for p in patterns:
        glob_re(p)
    return patterns


def matches(changed_paths, patterns):
    """Return the changed paths that match any pattern, in input order."""
    regexes = [glob_re(p) for p in patterns]
    return [f for f in changed_paths if any(r.match(f) for r in regexes)]


def is_terraform_changing(changed_paths, patterns):
    """Return True when any changed path matches any pattern."""
    return bool(matches(changed_paths, patterns))


def main(argv, stdin=sys.stdin):
    path = argv[0] if argv else FILTER_FILE
    try:
        patterns = load_patterns(path)
    except (OSError, ValueError) as e:
        print(f"::error::cannot evaluate the Terraform-changed filter: {e}", file=sys.stderr)
        return 2
    changed = [line.strip() for line in stdin if line.strip()]
    print("true" if is_terraform_changing(changed, patterns) else "false")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
