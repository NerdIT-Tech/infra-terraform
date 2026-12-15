# ADR-0045: Declare every org object; rulesets replace classic branch protection

**Status:** Accepted — extends 0023, 0029; amends 0001 (App permissions); expected-secrets file amended by [0052](0052-expected-secret-names-on-module-calls.md)
**Date:** 2026-12-15

## Context

An audit (issue #176) found live **managed objects** that Terraform did not
declare: the `infra-terraform` `main` ruleset, nine environments, Actions
variables, org settings and the owner's membership. Nothing detected **drift**.
`infra-terraform` also had classic branch protection and a (disabled) ruleset
overlapping.

## Decision

- Default-branch protection is a `github_repository_ruleset` in
  `modules/github-repository`; `github_branch_protection` is removed. Profile
  knobs map one-to-one: review count, status checks (strict), enable flag.
  `adopted_legacy` still creates none. `enforce_admins = false` becomes an
  org-admin bypass actor, matching classic behaviour.
- The module takes `environments` and `actions_variables` maps (default
  empty). `TF_AWS_PLAN_ROLE_ARN` and `TF_AWS_APPLY_ROLE_ARN` are derived from
  the `ci` role pair (0042); setting them by hand is rejected at plan time.
- `org.tf` declares org settings and the owner's membership. No teams until a
  second person joins.
- The existing ruleset (ID 19184025) is adopted by `import`. It is **not** a
  no-op: it is live but `disabled` and carries a merge queue. The declared
  ruleset is `active` and omits the merge queue, so the plan shows one update.
  Enforcing it is deliberate; the merge queue can be re-added when wanted.
- A scheduled `terraform-drift.yml` runs a plan with the read-only plan role,
  opens or updates one issue when the plan is non-empty and closes it when
  clean. Expected secret names are recorded in `.github/expected-secrets.json`
  and compared by `.github/scripts/check-secret-names.sh`. (Amended by
  ADR-0052: names now live on each module call as `secret_names`.)

## Hand-managed exceptions

- Secret values: never in state.
- The Terraform GitHub App and its permissions (0001): circular from CI.
- "Require two-factor authentication": the provider cannot set it. It is
  currently **off** and is switched on by hand.
- Environment-level variables (for example `homelab`'s `PROXMOX_*`, the
  `production` role ARNs): not yet declared; follow-up.
- `gitops`'s `PORKBUN_API_KEY` is a credential stored as a plain variable.
  It is not declared; move it to a secret.

## Rollout

Four plan-gated PRs (0003): org settings and membership; rulesets; environments
and variables; drift workflow. The App needs Administration, Environments,
Actions variables and organization Administration widened by hand before each.
`homeassistant-iac` stays out until it has a `main` branch.

## Consequences

- `ACME_EMAIL` is not managed by Terraform for now (#183): an unset value made
  the apply fail with a 422. gitops's live `ACME_EMAIL` variable is left alone
  and must be dropped from state by hand (`terraform state rm`) so apply does
  not delete it. Re-add it with a real value source when wanted.
- Removing a repo's classic protection and creating its ruleset happens in one
  apply; classic protection is destroyed as the ruleset is created.
