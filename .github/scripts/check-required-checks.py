#!/usr/bin/env python3
"""Fail if a required status check has no matching workflow job name.

ADR-0039 / ADR-0029: modules/github-repository/main.tf lists required status
checks as bare strings ("Plan", "Lint PR title"). A check name is the `name:`
of a job (or its id when it has no name) in a workflow that runs on
pull_request / pull_request_target. Rename the job without updating the
profile and the required check never reports, blocking every PR. This catches
that offline.

Checked:
- every `required_status_checks = [...]` list in the module (profile
  defaults), as before;
- this repository's effective list: a call-site override
  `policy = { required_status_checks = [...] }` on the repositories.tf module
  block whose `name` is this repo, else its profile's list.
Overrides on other repositories' blocks are skipped and reported: their
workflows live in those repos and are not read here (ADR-0044).

Stdlib only; the inputs have a fixed shape, so small parsers are used.

Usage: check-required-checks.py [--repositories=PATH] [--self=NAME]
                                [MODULE_MAIN_TF WORKFLOW_FILE...]
"""
import glob
import re
import sys

DEFAULT_MAIN = "modules/github-repository/main.tf"
DEFAULT_REPOSITORIES = "repositories.tf"
DEFAULT_WORKFLOWS = ".github/workflows/*.yml"
DEFAULT_SELF = "infra-terraform"
DEFAULT_PROFILE = "standard"


def _unquote(s):
    s = s.split(" #")[0].strip()
    if len(s) >= 2 and s[0] == s[-1] and s[0] in "\"'":
        return s[1:-1]
    return s


def _strip_hcl_comments(text):
    """Drop `#` and `//` line comments outside strings, so braces in comments
    don't upset block matching. Block comments are not used in this repo."""
    out = []
    for line in text.splitlines():
        in_str, cut = False, len(line)
        for i, ch in enumerate(line):
            if ch == '"' and (i == 0 or line[i - 1] != "\\"):
                in_str = not in_str
            elif not in_str and (ch == "#" or line.startswith("//", i)):
                cut = i
                break
        out.append(line[:cut])
    return "\n".join(out)


def _block_body(text, open_brace):
    """Text between the `{` at index open_brace and its matching `}`."""
    depth, in_str = 0, False
    for i in range(open_brace, len(text)):
        ch = text[i]
        if ch == '"' and text[i - 1] != "\\":
            in_str = not in_str
        elif in_str:
            continue
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return text[open_brace + 1:i]
    raise ValueError("unbalanced braces")


def _top_level(body):
    """Body with every nested {...} removed, leaving depth-1 attributes."""
    out, depth, in_str = [], 0, False
    for i, ch in enumerate(body):
        if ch == '"' and (i == 0 or body[i - 1] != "\\"):
            in_str = not in_str
        if not in_str and ch == "{":
            depth += 1
        if depth == 0:
            out.append(ch)
        if not in_str and ch == "}":
            depth -= 1
    return "".join(out)


def _named_block(text, name):
    """Body of the first `name = {` block in text, or None."""
    m = re.search(r"(?<![\w-])" + re.escape(name) + r"\s*=\s*\{", text)
    return _block_body(text, m.end() - 1) if m else None


def _checks_list(text):
    """Strings of the first `required_status_checks = [...]`, or None."""
    m = re.search(r"required_status_checks\s*=\s*\[([^\]]*)\]", text)
    return re.findall(r'"([^"]+)"', m.group(1)) if m else None


def parse_required_checks(text):
    """All strings in every `required_status_checks = [...]` list."""
    out = []
    for m in re.finditer(r"required_status_checks\s*=\s*\[([^\]]*)\]", text):
        out += re.findall(r'"([^"]+)"', m.group(1))
    return out


def profile_checks(main_text, profile):
    """The named profile's required_status_checks, or None if not found."""
    body = _named_block(_strip_hcl_comments(main_text), profile)
    return None if body is None else _checks_list(_top_level(body))


def parse_repositories(text):
    """One dict per module block: label, name, profile, override (or None)."""
    text = _strip_hcl_comments(text)
    repos = []
    for m in re.finditer(r'^module\s+"([^"]+)"\s*\{', text, re.M):
        body = _block_body(text, m.end() - 1)
        top = _top_level(body)
        name = re.search(r'^\s*name\s*=\s*"([^"]*)"', top, re.M)
        profile = re.search(r'^\s*profile\s*=\s*"([^"]*)"', top, re.M)
        policy = _named_block(body, "policy")
        repos.append({
            "label": m.group(1),
            "name": name.group(1) if name else None,
            "profile": profile.group(1) if profile else DEFAULT_PROFILE,
            "override": None if policy is None else _checks_list(_top_level(policy)),
        })
    return repos


def runs_on_pr(text):
    return re.search(r"^  pull_request(_target)?:", text, re.M) is not None


def parse_job_names(text):
    """Check names reported by jobs: `name:` if set, else the job id."""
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
    return [j.get("name", j["id"]) for j in names]


def missing_checks(required, workflow_texts):
    reported = set()
    for text in workflow_texts:
        if runs_on_pr(text):
            reported.update(parse_job_names(text))
    return sorted(set(c for c in required if c not in reported))


def self_checks(main_text, repos_text, self_name):
    """(effective checks for self_name, source description, skipped notes).

    Returns checks None when the repo or its profile list can't be found."""
    skipped, mine = [], None
    for r in parse_repositories(repos_text):
        if r["name"] == self_name:
            mine = r
        elif r["override"] is not None:
            skipped.append(f"module.{r['label']} ({r['name']}) overrides "
                           f"required_status_checks; its workflows live in that "
                           f"repo and are not checked here (ADR-0044)")
    if mine is None:
        return None, f"no module block with name = \"{self_name}\"", skipped
    if mine["override"] is not None:
        return mine["override"], f"module.{mine['label']} policy override", skipped
    checks = profile_checks(main_text, mine["profile"])
    if checks is None:
        return None, f"profile \"{mine['profile']}\" has no required_status_checks", skipped
    return checks, f"profile {mine['profile']}", skipped


def main(argv):
    opts = {"repositories": DEFAULT_REPOSITORIES, "self": DEFAULT_SELF}
    args = []
    for a in argv:
        key = a[2:].split("=", 1)[0] if a.startswith("--") else None
        if key in opts and "=" in a:
            opts[key] = a.split("=", 1)[1]
        else:
            args.append(a)
    main_tf = args[0] if args else DEFAULT_MAIN
    wf_files = args[1:] or sorted(glob.glob(DEFAULT_WORKFLOWS))
    main_text = open(main_tf).read()
    profile_required = parse_required_checks(main_text)
    texts = [open(f).read() for f in wf_files]
    if not profile_required or not texts:
        print(f"error: parsed {len(profile_required)} required checks from {main_tf} and "
              f"{len(texts)} workflows; layout changed? update the parser", file=sys.stderr)
        return 2
    own, source, skipped = self_checks(
        main_text, open(opts["repositories"]).read(), opts["self"])
    if own is None:
        print(f"error: {opts['repositories']}: {source}; layout changed? "
              f"update the parser", file=sys.stderr)
        return 2
    for note in skipped:
        print(f"skip: {note}")
    status = 0
    missing = missing_checks(profile_required, texts)
    if missing:
        print(f"::error::{main_tf} requires status checks that no pull_request workflow "
              f"job reports (ADR-0039): {missing}", file=sys.stderr)
        status = 1
    missing_own = missing_checks(own, texts)
    if missing_own:
        print(f"::error::{opts['self']} requires status checks ({source}) that no "
              f"pull_request workflow job reports (ADR-0039): {missing_own}",
              file=sys.stderr)
        status = 1
    if status == 0:
        print(f"ok: {len(set(profile_required))} profile checks and {len(set(own))} "
              f"{opts['self']} checks ({source}) all match a workflow job name")
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
