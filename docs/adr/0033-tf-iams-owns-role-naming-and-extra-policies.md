# ADR-0033: tf-iams attaches extra policies and owns the role-name convention

**Status:** Accepted — extends 0027, 0028, 0032
**Date:** 2026-12-15

## Context

`trust-root.tf` (hand-applied, ADR-0028) attached three inline policies to
infra-terraform's own roles from outside `modules/aws/tf-iams` (ADR-0027),
using the `plan_role_name` / `apply_role_name` outputs:
`manage-other-repo-ci-roles` (apply), `read-other-repo-ci-roles` and
`read-state-backend` (plan). It also restated the module's `<repo>-plan` /
`<repo>-apply` naming rule as the globs `role/*-plan` and `role/*-apply`
in two policies. The convention therefore had two definitions that could
drift. The root `moved` blocks also still targeted
`module.infra_terraform_roles.aws_iam_role.plan` and the old policy
addresses, which ADR-0032 renamed inside the module.

## Decision

1. The module takes `extra_plan_policies` and `extra_apply_policies`
   (`map(string)`, policy name to policy JSON, default `{}`) and attaches
   each as `aws_iam_role_policy.extra["<kind>/<name>"]` on the matching
   role. Policy names are unchanged, so IAM sees no change.
2. The module outputs `role_name_globs` (`["*-plan", "*-apply"]`, built from
   the same `local.roles` suffixes that name the roles). `trust-root.tf`
   builds its two `role/<glob>` ARN lists from it with the account id, in
   one local. The convention has one definition.
3. `trust-root.tf` passes the three documents to the module and drops the
   three standalone `aws_iam_role_policy` resources. Their `moved` blocks
   target `aws_iam_role_policy.extra[...]`.
4. Cycle (DenySelfModification names the module's own role ARNs, and that
   policy now goes into the same module): chosen resolution is to keep using
   `module.infra_terraform_roles.plan_role_arn` / `apply_role_arn`. There is
   no cycle, because Terraform orders by individual nodes, not whole
   modules: the policy resource depends on the input variable, which depends
   on the document, which depends on the role-ARN outputs, which depend on
   the roles. The roles do not depend on the extra policies. This was
   checked with an offline `terraform plan` of a scratch config using the
   same shape (no cycle, 6 to add). Rejected: rebuilding the ARNs from
   `${repo_name}-plan` and the account id, which restates the convention a
   second time and needs a test to prove it equals the real ARN. The globs
   output depends only on constants, so it adds no edge to a resource.
5. Stale root `moved` blocks: the four role and state-policy moves target the
   module's pre-ADR-0032 addresses (`aws_iam_role.plan`,
   `aws_iam_role_policy.plan_state_access`, and the `apply` equivalents) and
   chain through the module's own `moved` blocks to the final addresses. The
   first attempt pointed them straight at the final addresses, on the theory
   that this avoided a chain. It fails: the module's blocks apply to every
   module instance, `infra_terraform_roles` included, so Terraform sees two
   sources for one destination and `plan` stops with "Ambiguous move
   statements". Only the new `extra[...]` policies, which have no module-side
   move, go straight to their final address.

`plan_role_arn`, `apply_role_arn`, `plan_role_name` and `apply_role_name`
stay: the ARNs are used by the root `outputs.tf`, and the names are pinned
by an existing test and may be used by consumers. They can be removed later.

## Alternatives considered

- Keep attaching policies in `trust-root.tf`. Rejected: needs the name
  outputs and keeps the naming rule restated.
- Compute the Deny inside the module. Rejected: the deny list is a
  caller-specific policy, and the module is also used by `ci_roles`.
- A single `extra_policies` map keyed by kind. Rejected: two variables are
  simpler to read at the call site.

## Consequences

- `trust-root.tf` is hand-applied (ADR-0026, ADR-0028). CI's plan is green,
  but its apply fails with AccessDenied. After review an admin must apply
  with an admin session open. Expected plan: only "has moved" entries (two
  roles, two state-access policies, three extra policies) and 0 to add,
  0 to change, 0 to destroy. Anything else means stop.
- Offline evidence only: tests in `modules/aws/tf-iams/tests` assert that
  extra policies attach with the given names, render the given JSON and
  attach to the role of their kind; the ADR-0032 legacy fixtures are
  unchanged. No real plan has been run.
- Policy names and the `<kind>/<name>` keys are state addresses: renaming
  either replaces the IAM object or needs a new `moved` block. Two kinds
  may use the same policy name.
- Without extra policies the module's plan is unchanged, so `ci_roles` sees
  no diff.
- Interaction with 0032: the extra policies are a third `for_each` resource,
  not a field of `local.roles`, because their content comes from the caller.
- Keep the root `moved` blocks until the hand-apply has happened.
