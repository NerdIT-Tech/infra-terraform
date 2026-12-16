# ADR-0007: The Terraform pipeline uses NerdIT-Tech/.github's composite actions

**Status:** Accepted

## Decision

- `terraform-pr.yml`, `terraform-apply.yml` and `terraform-drift.yml` call
  `terraform-lint-scan`, `terraform-init-s3`, `terraform-plan`,
  `terraform-release-lock` and `resolve-pr` from
  `NerdIT-Tech/.github/.github/actions/<name>`, pinned to the floating
  `<name>/v1` major tag.
- `resolve-pr` is pinned to `resolve-pr/v1.0.0` until a `resolve-pr/v1` tag
  exists.
- `.github/actions/semantic-pull-request` stays local (see Tripwires).

## Why

A fix to shared pipeline logic lands once upstream and reaches every repo
through the `v1` tag, instead of being copied by hand.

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
- `NerdIT-Tech/.github`'s release automation has skipped tags before
  (NerdIT-Tech/.github#42). A higher tag isn't proof a fix landed. When a fix
  matters, read the file at the tag.
- These actions assume this repo's AWS roles and touch its state lock, so
  `NerdIT-Tech/.github`'s review and release flow is part of this repo's
  trust boundary.
