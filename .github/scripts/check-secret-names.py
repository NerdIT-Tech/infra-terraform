#!/usr/bin/env python3
"""Compare each org repo's live Actions secret NAMES with what Terraform expects.

ADR-0052: each repository's module call declares `secret_names`; the root
output `expected_secret_names` maps repo name to those names. This reads that
output from `terraform show -json <plan>` (planned values, so the code is the
truth, not the last apply) and compares it with the live names. Values are
never read.

Semantics (unchanged from the shell script it replaces, ADR-0045):
  - Only live, non-archived repos are checked.
  - A live repo with no entry in the map is expected to have no secrets.
  - An entry for a repo that is not live (or archived) is ignored.
Exit 0 when every live repo matches, 1 on any difference, 2 when the expected
map cannot be read from the plan.

Usage: terraform show -json tfplan | check-secret-names.py --plan - [--org ORG]
       [--live FILE]
--live takes a JSON map repo -> [secret names] instead of querying GitHub.
Without it, needs `gh` with a token that can list repo secrets.
"""
import argparse
import json
import subprocess
import sys

OUTPUT = "expected_secret_names"


class PlanError(Exception):
    pass


def expected_from_plan(plan):
    """The expected_secret_names output (repo -> sorted names) from plan JSON."""
    out = ((plan.get("planned_values") or {}).get("outputs") or {}).get(OUTPUT)
    if out is None or "value" not in out:
        raise PlanError(f"the plan has no known '{OUTPUT}' output")
    value = out["value"]
    if not isinstance(value, dict) or not all(isinstance(v, list) for v in value.values()):
        raise PlanError(f"'{OUTPUT}' is not a map of repo name to a list of names")
    return {repo: sorted(set(names)) for repo, names in value.items()}


def compare(expected, live):
    """Return (exit_code, lines). `live` maps every live repo to its secret names."""
    lines = []
    for repo in sorted(live):
        have = set(live[repo])
        want = set(expected.get(repo, []))
        if have == want:
            continue
        note = "" if repo in expected else f" (no entry in {OUTPUT}: expected none)"
        lines.append(f"::error::secret names differ for {repo}{note}")
        lines += [f"- missing: {n}" for n in sorted(want - have)]
        lines += [f"+ unexpected: {n}" for n in sorted(have - want)]
    if not lines:
        return 0, ["Secret names match for every live repository."]
    return 1, lines


def gh_lines(*args):
    out = subprocess.run(["gh", *args], check=True, capture_output=True, text=True).stdout
    return [line for line in out.splitlines() if line]


def fetch_live(org):
    repos = gh_lines("repo", "list", org, "--no-archived", "--limit", "200",
                     "--json", "name", "--jq", ".[].name")
    return {
        repo: gh_lines("api", f"repos/{org}/{repo}/actions/secrets", "--paginate",
                       "--jq", ".secrets[].name")
        for repo in repos
    }


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--plan", default="-", help="plan JSON file, or - for stdin")
    ap.add_argument("--org", default="NerdIT-Tech")
    ap.add_argument("--live", help="JSON map repo -> [secret names]; skips the GitHub API")
    args = ap.parse_args(argv)

    raw = sys.stdin.read() if args.plan == "-" else open(args.plan).read()
    try:
        expected = expected_from_plan(json.loads(raw))
    except (PlanError, json.JSONDecodeError) as e:
        print(f"::error::cannot read expected secret names: {e}")
        return 2

    if args.live:
        with open(args.live) as f:
            live = json.load(f)
    else:
        live = fetch_live(args.org)

    code, lines = compare(expected, live)
    print("\n".join(lines))
    return code


if __name__ == "__main__":
    sys.exit(main())
