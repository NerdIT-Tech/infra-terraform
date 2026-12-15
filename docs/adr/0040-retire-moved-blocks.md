# ADR-0040: Retire accumulated `moved` blocks once every state has applied them

**Status:** Proposed — extends 0026, 0028, 0032, 0033
**Date:** 2026-12-15

## Context

Two sets of `moved` blocks accumulated during the ADR-0032/0033 refactors:

- `modules/aws/tf-iams/main.tf`: 4 blocks from the pre-ADR-0032 addresses
  (`aws_iam_role.plan|apply`, `aws_iam_role_policy.plan|apply_state_access`)
  to `aws_iam_role.this[...]` and `aws_iam_role_policy.state_access[...]`.
- `trust-root.tf`: 7 blocks from hand-rolled addresses to
  `module.infra_terraform_roles.*`. Four of them target the module's
  pre-ADR-0032 addresses and rely on the module's own blocks to finish the
  chain (ADR-0033).

`trust-root.tf` is hand-applied with admin credentials (ADR-0026, ADR-0028).
CI cannot show that those moves have been applied, and the author of this
change cannot read real state. Nothing in the repo proves the moves are done.

## Decision

Remove all 11 `moved` blocks, in two commits: `trust-root.tf` first, then
`tf-iams`. The order matters: the trust-root blocks name the module's
pre-0032 addresses, so they must go before (or with) the module blocks.

**Precondition (not verified by this change):** every state that contains
these resources has already applied the moves. That includes the hand-applied
`infra_terraform_roles` in trust-root state and every other `tf-iams`
consumer state. If any state has not applied them, the next plan proposes
destroying and recreating the CI IAM roles, which can lock CI out.

The PR stays a draft until a human completes the checklist below.

## Alternatives considered

- Keep the blocks indefinitely: zero risk, but permanent clutter, and the
  ambiguous-move constraint (ADR-0033) stays a trap for the next rename.
- Remove them on a date, with no check: rejected, nothing proves the apply.

## Consequences

- Any state that has not applied the moves will plan a destroy/create of
  the roles. Check before merging.
- Future renames add new `moved` blocks and should record when they can be
  removed.

### Checklist for the human, before merging

- [ ] Run `terraform plan` in the repo root with admin credentials against
      real trust-root state. Confirm no create/destroy of
      `module.infra_terraform_roles.*` roles or policies, and no resources
      at the old addresses remain (`terraform state list | grep -E
      'infra_terraform_(plan|apply)|plan_reads|apply_manages'`).
- [ ] Confirm `terraform state list` shows
      `module.infra_terraform_roles.aws_iam_role.this["plan"]` and
      `["apply"]`, `aws_iam_role_policy.state_access[...]` and
      `aws_iam_role_policy.extra[...]` (three entries).
- [ ] Repeat the plan check for every other consumer of `modules/aws/tf-iams`
      (the CI role pairs in `ci-roles.tf`) in the real backend.
- [ ] Only then mark the PR ready and squash-merge.

## Addendum: `import` blocks and the gitops `moved` block

Same rule, same human gate, applied to the rest of the root module:

- Removed: the `import` blocks for the repository, org settings, owner
  membership and `main` ruleset (applies #178 and #179 succeeded), and the
  `moved` block `module.ci_roles["gitops"]` → `module.gitops.module.ci[0]`
  (#171 applied).
- Kept: the environment, deployment-policy and Actions-variable imports. The
  apply for #180 failed, so they are not known to be in state. Remove them in
  a follow-up once an apply lands clean.
- Removing an import that never applied makes the next plan try to create an
  object that already exists, so the human check is a plan reading
  `0 to add, 0 to change, 0 to destroy`, plus no create/destroy of the
  gitops CI role pair.
