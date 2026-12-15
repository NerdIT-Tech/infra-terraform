# ADR-0032: tf-iams generates plan and apply roles from one definition

**Status:** Accepted — extends 0020, 0027
**Date:** 2026-12-15

## Context

`modules/aws/tf-iams` (ADR-0020) held two near-identical copies of each
resource: a trust document, a role, a state-access document, and an inline
policy, once for plan and once for apply. Any change (a new condition, a new
statement) had to be made twice and could drift. A planned follow-up adds
extra policies to both roles, which would triple the duplication.

The module is used by `module.ci_roles` (`ci-roles.tf`) and by
`module.infra_terraform_roles` (`trust-root.tf`, ADR-0027). The latter is
hand-applied because CI's apply role cannot modify its own IAM (ADR-0019,
ADR-0026, ADR-0028), so the change must not produce any create, update, or
destroy there.

## Decision

Both role kinds come from one `local.roles` map keyed `plan` / `apply`. It
holds the role-name suffix, sub values, workflow patterns, policy name, and
the one state-access statement that differs (sid and actions). Four
`for_each` resources replace the eight: `data.aws_iam_policy_document.trust`,
`aws_iam_role.this`, `data.aws_iam_policy_document.state_access`, and
`aws_iam_role_policy.state_access`.

The module interface is unchanged: same variables, same outputs, same role
names (`<repo>-plan` / `<repo>-apply`), same policy names
(`terraform-state-read` / `terraform-state-read-write`), same rendered JSON
(sids and statement order included).

In-module `moved` blocks map each old address to its `["plan"]` / `["apply"]`
instance: `aws_iam_role.{plan,apply}` to `aws_iam_role.this[...]`, and
`aws_iam_role_policy.{plan,apply}_state_access` to
`aws_iam_role_policy.state_access[...]`.

## Alternatives considered

- Leave the duplication. Rejected: the follow-up change would multiply it.
- A shared child module for one role kind, called twice. Rejected: adds a
  module layer and still needs `moved` blocks, with no extra benefit over
  `for_each`.
- Rename role keys or policy names while here. Rejected: that replaces IAM
  objects and would break the state-only guarantee.

## Consequences

- A `moved` block only changes the state address. Provider arguments are
  unchanged (same names, same JSON), so no resource has a diff. The tests in
  `modules/aws/tf-iams/tests/policies.tftest.hcl` pin this: the legacy
  fixtures still match byte-for-byte, and a test asserts role names, policy
  names, outputs, and sid order.
- The first apply after merge is a state-only move. For
  `module.infra_terraform_roles`, which is hand-applied, the plan shows four
  "has moved" entries (two roles, two role policies) and nothing else.
  `module.ci_roles["<repo>"]` shows the same four moves per repo, which CI
  applies. The hand-applier must confirm "0 to add, 0 to change, 0 to
  destroy" before applying.
- The root `moved` blocks in `trust-root.tf` still point at the old
  `aws_iam_role.plan` addresses. They chain through the in-module moves and
  are harmless; clean them up in a later change that owns `trust-root.tf`.
- Role keys `plan` / `apply` are now part of state addresses. Renaming them
  is a state move and needs its own `moved` block.
- Keep the in-module `moved` blocks until all consumers' state has applied
  them.
