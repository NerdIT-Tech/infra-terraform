# ADR-0008: Only a break-glass owner can bypass infra-terraform's `main` ruleset

**Status:** Accepted

## Decision

- infra-terraform's `main` ruleset keeps the organization-admin bypass.
  `module "infra_terraform"` doesn't set `enforce_admins`.
- `michaeldcanady-admin` is the break-glass org owner
  (`github_membership.break_glass` in `org.tf`). Its credentials are held
  offline with a hardware key, and it isn't used day to day.
- The daily account is an org `member`. It gets push access through the
  `engineering` team (`teams.tf`). `default_repository_permission` stays
  `read`.
- To escalate, open a plan-gated PR that makes the daily account `admin`,
  then a second PR to revert it. Use the break-glass account only when the
  pipeline can't run that PR.

## Why

With one maintainer, enforcing the ruleset on admins means a broken pipeline
can't merge its own fix without a manual UI change first. Moving owner rights
to an offline account keeps that recovery path while the daily account is
bound by the required `Plan` check. The org's free plan has no custom roles.

## Rejected alternatives

- **`enforce_admins = true` (#140):** blocks recovery from pipeline outages.
- **`default_repository_permission = "write"`:** gives every member push
  access to every repo.

## Tripwires

- A bypass merge has no reviewed plan, so the apply plans fresh on `main`.
  The `production` approval gate (ADR-0002) and the destroy gate (ADR-0006)
  still run.
- Never demote the last accepted owner in the same apply that adds another.
- Terraform doesn't manage direct collaborators. After creating a repo, check
  `repos/<repo>/collaborators?affiliation=direct` for stray admin grants.
- When a second maintainer joins, raise `required_approving_review_count` and
  set `enforce_admins = true` in the same PR.
