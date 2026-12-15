# ADR-0052: Expected secret names are declared on each repository's module call

**Status:** Accepted — amends 0045 (expected-secrets file); extends 0030
**Date:** 2026-12-15

## Context

ADR-0045 recorded each repository's expected Actions secret **names** in
`.github/expected-secrets.json`, keyed by bare repo-name strings, and compared
them with the live names in `.github/scripts/check-secret-names.sh`, run only by
the scheduled drift job. The names restated repository identity as strings,
which ADR-0030 moved away from: nothing checked the keys against
`repositories.tf`, so a rename or typo drifted silently. The shell script had
no tests.

## Decision

- `modules/github-repository` takes an optional `secret_names` (set of
  strings, default empty) and outputs it sorted as `expected_secret_names`.
  Nothing is created from it. Names use the same rules as Actions variable
  names (no `GITHUB_` prefix), checked at plan time.
- A module call carries secret **names only, never values**. Secret values
  stay hand-managed and out of state (ADR-0045's exception is unchanged).
- The root output `expected_secret_names` maps `module.<repo>.name` to
  `module.<repo>.expected_secret_names`. It lists every repository module
  explicitly; ADR-0030 rejected a `for_each` registry over all repos.
- `terraform-drift.yml` saves its plan (`-out=tfplan`) and reads the output
  from `terraform show -json tfplan` (`planned_values.outputs`), so the code
  is the source of truth, not the last apply. `terraform output` would read
  state: a merged but not yet applied (or failed) change would be checked
  against stale names, and a new output would be missing until first applied.
- `.github/scripts/check-secret-names.py` (stdlib, table-tested by
  `test_check_secret_names.py`) replaces the shell script with the same
  semantics: live, non-archived repos only (`gh repo list`, `gh api
  .../actions/secrets`); a live repo with no entry must have no secrets; an
  entry for a repo that is not live is ignored. It exits 1 on a difference and
  2 when the plan has no readable output (for example, the plan failed); the
  drift issue reports either. `.github/expected-secrets.json` and the shell
  script are deleted.

## Alternatives considered

- **Keep the JSON file and check its keys against `repositories.tf`.** Still
  two places to edit per repository, plus a second checker.
- **Read the output from state (`terraform output -json`).** Simpler, but
  checks the last-applied names, not the code; see above.
- **A `for_each` registry to build the root map.** Rejected by ADR-0030: it
  moves every repo module's address.

## Consequences

- Adding or removing an expected secret: edit `secret_names` on that
  repository's module call. The PR plan shows an output change only; no
  managed object changes.
- Adding a repository module: add one line to the root
  `expected_secret_names` output. If it is forgotten and the repo has
  secrets, the drift check flags the repo as having no entry.
- Never put a secret value in `secret_names` or any other module argument:
  arguments are stored in state and shown in plans.
- The first drift run after merging a change to `secret_names` reports an
  output-only plan difference until the change is applied.
