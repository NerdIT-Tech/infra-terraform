# ADR-0046: Archive repositories on destroy and gate repository deletes in the plan

**Status:** Accepted — amends 0023
**Date:** 2026-12-15

## Context

ADR-0023 put `lifecycle { prevent_destroy = true }` on `github_repository.this`
to stop a removed `module` block in `repositories.tf` from deleting a repo. It
does not. `prevent_destroy` is part of the resource's configuration, so
removing or renaming the module block removes the rule with it, and the plan
shows an ordinary destroy. The reviewer then approves it at the `production`
gate like any other plan. The GitHub App has Administration: write (ADR-0001),
and `archive_on_destroy` was unset, so the repo, its issues, PRs and history
are gone. For `infra_terraform` this is the self-deletion ADR-0023 said it
closed (#136).

## Decision

Three layers; `prevent_destroy` stays.

1. `github_repository.this` sets `archive_on_destroy = true`. A destroy
   archives the repo, which can be unarchived.
2. `.github/scripts/check-no-destroy.py` reads `terraform show -json` of the
   plan and fails on any `delete` action (replacements included) on a
   `github_repository`. `terraform-pr.yml` runs it in the `Plan` job, so the
   required `Plan` check fails. It runs before the plan artifact is uploaded.
3. `terraform-apply.yml` runs the same script in the `Apply` job on the exact
   plan file about to be applied.

The only way past the gate is the `allow-destroy` label on the PR. The script
reads labels from the API at run time, so adding the label and re-running the
job works. A direct push or `workflow_dispatch` has no PR and cannot opt in.

`prevent_destroy` still blocks destroy and replace caused by an attribute
change while the block exists. It does not protect against a removed block;
layers 1-3 do.

## Alternatives considered

- **Only `archive_on_destroy`.** Rejected: it limits the damage but still lets
  a surprise destroy through review unnoticed.
- **Remove `prevent_destroy`.** Rejected: it still stops replacement, which
  is cheap to keep.
- **A new required status check for the gate.** Rejected: running it inside
  `Plan` reuses a check name that always reports (ADR-0015, ADR-0039).
- **Gate more resource types.** Not now: this covers GitHub repositories only.
  AWS IAM roles need their own issue if wanted.

## Consequences

- Deleting a repo for real takes three steps: the `allow-destroy` label,
  removing `archive_on_destroy`, and removing `prevent_destroy`. Without
  removing `archive_on_destroy` the apply archives instead of deleting.
- The `allow-destroy` label must exist in the repository. Create it before
  the first intended delete.
- Renaming a module block needs a `moved {}` block, or the gate fires.
- The gate matches resource type `github_repository` only; a renamed type or
  a new repo-like resource is not covered.
