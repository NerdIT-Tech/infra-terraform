# ADR-0006: Repository deletes are archived and gated in the plan

**Status:** Accepted

## Decision

Three layers guard every `github_repository`:

1. `archive_on_destroy = true`: a destroy archives the repo instead of
   deleting it.
2. `.github/scripts/check-no-destroy.py` fails the required `Plan` check on
   any `delete` or replace of a `github_repository`, before the plan artifact
   is uploaded.
3. The `Apply` job runs the same script on the exact plan it's about to
   apply.

The only way past the gate is the `allow-destroy` label on the PR. A direct
push or `workflow_dispatch` can't opt in. `prevent_destroy` stays on the
resource.

## Why

`prevent_destroy` lives in the resource's own configuration. Removing or
renaming a repository's entry in `local.repositories` removes the guard with it, and the plan shows an
ordinary destroy that a reviewer can approve without noticing. For
infra-terraform that deletes the repo running the pipeline.

## Rejected alternatives

- **Only `archive_on_destroy`:** limits damage but still lets a surprise
  destroy through review.
- **A new required check:** running inside `Plan` reuses a check that always
  reports.

## Tripwires

- Really deleting a repo takes three steps: the `allow-destroy` label,
  removing `archive_on_destroy`, and removing `prevent_destroy`.
- The `allow-destroy` label must exist in the repo before the first intended
  delete.
- The gate matches the resource type `github_repository` only. Other resource
  types, IAM roles included, aren't covered.
