# ADR-0039: Workflow session setup stays per job; required check names are tested against job names

**Status:** Accepted — extends 0010, 0029
**Date:** 2026-12-15

## Context

`terraform-pr.yml` (`plan`) and `terraform-apply.yml` (`plan`, `apply`) each
repeat a four-variable `env:` block (`GITHUB_APP_ID`,
`GITHUB_APP_INSTALLATION_ID`, `GITHUB_APP_PEM_FILE`,
`TF_VAR_state_bucket_name`). `TF_VERSION`, `TF_IN_AUTOMATION` and the
`terraform-state` concurrency group are already declared once per workflow;
the only cross-file repeat is the same two-line env and concurrency stanza in
both files. Separately, the `terraform_iac` profile (ADR-0029) requires the
status checks `Plan` and `Lint PR title` as bare strings. They must equal job
names in the workflows; renaming a job leaves a required check that never
reports and blocks every PR.

## Decision

- **Not deduplicated: the per-job env blocks.** Applying the deletion test:
  - A workflow-level `env:` would expose `GITHUB_APP_PEM_FILE` to every job,
    including `validate` and `cleanup-pr-comment`, which do not need it. That
    widens exposure of the App private key (ADR-0010/0012 least privilege)
    for a saving of about 12 lines.
  - Splitting the block (non-secrets at workflow level, the PEM per job)
    removes only three lines per job and makes the env come from two places.
  - A composite action cannot read `secrets`; the PEM would have to be passed
    as an input, and the env would still be set per job. It adds a file and
    the `./`-resolution caveat of ADR-0021 and moves no lines.
  - Job `permissions:`, the read-only plan vs read-write apply role split, and
    the `production` environment on `apply` are unchanged. The workflows are
    unchanged.
- **Done: the required check names are pinned by a test.**
  `.github/scripts/check-required-checks.py` reads every string in
  `required_status_checks` in `modules/github-repository/main.tf` and fails
  unless each equals the `name:` (or id, if unnamed) of a job in a workflow
  triggered by `pull_request` or `pull_request_target`. The
  `required-checks.yml` workflow runs it, plus a table test
  (`test_check_required_checks.py`), on PRs touching the module, workflows or
  scripts. Profile values are unchanged, so no repository's policy changes.

## Alternatives considered

- **Workflow-level `env:` for everything.** Rejected: widens PEM exposure.
- **Composite "session setup" action.** Rejected: indirection with no line
  savings, and it cannot own the secret.
- **Derive required checks from the workflows (a data source or generated
  file).** Rejected: Terraform cannot read workflow files portably, and the
  profile is deliberately explicit policy.
- **Extend `profiles.tftest.hcl`.** Rejected: the mock-provider test cannot
  read `.github/workflows/`; it would need an external data source.

## Consequences

- Renaming the `Plan` job, or the `Lint PR title` caller job, now fails
  `required-checks` unless the profile changes in the same PR.
- The checker counts only workflows with a top-level `pull_request` or
  `pull_request_target` trigger, so `terraform-apply.yml`'s `Plan` job does
  not satisfy the `Plan` requirement. A reusable-workflow caller reports the
  caller job's name, which is what is checked.
- `required-checks` is not a required check; it runs only when its inputs
  change. The parser is deliberately small and exits 2 if the layout stops
  matching.
- Adding a fourth job that needs the App credentials means copying the env
  block; keep the PEM job-scoped.
