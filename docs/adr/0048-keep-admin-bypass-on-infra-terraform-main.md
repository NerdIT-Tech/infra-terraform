# ADR-0048: Keep the organization-admin bypass on infra-terraform's `main`

**Status:** Accepted — extends 0045, 0023
**Date:** 2026-12-15

## Context

`infra-terraform`'s default-branch ruleset (ADR-0045) lets organization admins
bypass it, and the `terraform_iac` profile requires 0 approving reviews
because there is one maintainer. Issue #140 proposed `enforce_admins = true`,
so the required `Plan` check and the up-to-date-branch rule would bind admins
too. The cost: when the pipeline itself is broken, nobody can merge the fix.
Recovery would mean switching enforcement off in the GitHub UI first.

## Decision

Keep the bypass. `module "infra_terraform"` does not set `enforce_admins`.
Close #140 as not planned.

## Alternatives considered

- **`enforce_admins = true` (#140).** Rejected for now: with one maintainer
  it adds a manual UI step to every pipeline outage and protects against
  nobody but that maintainer.

## Consequences

- An admin can merge to `main` without a passing `Plan` check. A bypass merge
  has no reviewed plan artifact, so the apply workflow plans on `main`
  instead (the fallback path in `terraform-apply.yml`). The `production`
  approval gate and the repository-destroy gate (ADR-0046) still run there,
  so they remain the backstop.
- Revisit when a second maintainer joins: raise
  `required_approving_review_count` and set `enforce_admins = true` in the
  same PR.
- The up-to-date requirement (`strict_required_status_checks_policy`) is set
  only when a profile lists required checks. `terraform_iac` does, but a
  future profile with none would not get it.
