# ADR-0007: The Terraform pipeline uses NerdIT-Tech/actions's composite actions

**Status:** Accepted

## Decision

- `terraform-pr.yml`, `terraform-apply.yml` and `terraform-drift.yml` call
  `terraform-lint-scan`, `terraform-init-s3`, `terraform-plan`,
  `terraform-release-lock` and `resolve-pr` from
  `NerdIT-Tech/actions/.github/actions/<name>`, pinned to the floating
  major tag. `terraform-lint-scan`, `terraform-init-s3` and `terraform-plan`
  run OpenTofu and are on `v2`; `v1` runs Terraform (ADR-0013).
  `terraform-release-lock` and the plan-lock actions (ADR-0010) don't run the
  CLI and are on `v1`. They reach `terraform-init-s3` through the local
  `terraform-job` action.
- `resolve-pr` is pinned to `resolve-pr/v1.0.0` until a `resolve-pr/v1` tag
  exists.
- `.github/actions/semantic-pull-request` stays local (see Tripwires).
- `.github/actions/terraform-job` is local. It is the setup every
  Terraform job runs: it reads `.opentofu-version`, exports the GitHub App
  credentials and `TF_VAR_state_bucket_name`, and calls `terraform-init-s3`
  with the plan or apply role. It wires this repo's own variables and secret
  names, so it has nothing to share upstream.

## Why

A fix to shared pipeline logic lands once upstream and reaches every repo
through the major tag, instead of being copied by hand.

## Rejected alternatives

- **Keep local copies:** every fix has to be re-applied here.
- **Pin to commit SHAs:** these actions have real release tags. Major-tag
  pinning matches the third-party actions in this repo.

## Tripwires

- Every `./`-relative `uses:`, including one nested inside a composite action
  or reusable workflow from another repo, resolves against **this** repo's
  checkout. `semantic-pull-request` stays local because
  `reusable-semantic-pr-title.yml` references it that way
  (NerdIT-Tech/.github#34). Check that issue is fixed before deleting it.
- `terraform-job` works only as `./.github/actions/terraform-job`, after
  `actions/checkout`, in a workflow of this repo. Don't move it upstream or
  call it from a reusable workflow in another repo. A composite action can't
  read `vars` or `secrets`, so callers pass `toJSON(vars)` and
  `secrets.TF_GITHUB_APP_PEM` as inputs.
- `NerdIT-Tech/actions`'s release automation has skipped tags before
  (NerdIT-Tech/.github#42). A higher tag isn't proof a fix landed. When a fix
  matters, read the file at the tag.
- These actions assume this repo's AWS roles and touch its state lock, so
  `NerdIT-Tech/actions`'s review and release flow is part of this repo's
  trust boundary.
