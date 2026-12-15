# ADR-0027: infra-terraform's own CI role pair uses modules/aws/tf-iams

**Status:** Accepted — amends 0019 and 0026 (who applies is unchanged)
**Date:** 2026-12-15

## Context

`state-backend.tf` hand-rolled infra-terraform's own plan/apply role pair
(trust documents, state-access documents, roles, inline policies). That
duplicated the OIDC trust shape (ADR-0013 `@*` wildcards) and the
state-key/`.tflock` grants already implemented in `modules/aws/tf-iams`
(ADR-0020), so a fix to one copy could silently miss the other.

## Decision

- The own role pair is `module "infra_terraform_roles"` in
  `state-backend.tf`, calling `modules/aws/tf-iams` with
  `repo_name = "infra-terraform"`, `state_keys = ["terraform.tfstate"]`,
  `plan_refs = ["main"]`, `plan_environment = null` (ADR-0012),
  `apply_refs = []`, `apply_environment = "production"`.
- Role names stay `infra-terraform-plan` / `infra-terraform-apply`.
  `moved` blocks map the old addresses to `module.infra_terraform_roles.*`,
  so the migration is moves only: no create, destroy or replace.
- The module gains `plan_role_name` / `apply_role_name` outputs. The
  self-referential policies (`apply_manages_other_repo_roles` with
  `DenySelfModification`, `plan_reads_other_repo_roles`,
  `plan_reads_state_backend`) stay in `state-backend.tf` and attach to the
  module's roles.
- `modules/aws/tf-iams/tests/` holds offline `terraform test` cases. Their
  fixtures are the JSON the pre-migration documents rendered, so any drift
  in the module's output for this pair fails the test.

## Alternatives considered

- **Keep the hand-rolled copy** — rejected: two implementations of the same
  trust and state-access logic.
- **Move the pair into `ci-roles.tf`** — rejected: CI would then apply its
  own roles, which ADR-0019/0026 forbid.

## Consequences

- Where the code lives changes, not who applies it. Changes to
  `state-backend.tf`, including the module call and its `moved` blocks, are
  hand-applied with admin credentials (ADR-0026). The PR that introduces
  this change fails its CI apply with `AccessDenied` by design; apply it by
  hand after merge.
- A change to `modules/aws/tf-iams` now also changes infra-terraform's own
  roles, and so is hand-applied too, even though other repos' pairs apply
  through CI. Keep an admin session open while applying.
- `DenySelfModification` is unchanged and now references the module's role
  ARN outputs.
