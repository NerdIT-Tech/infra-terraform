# ADR-0049: A break-glass owner account; the daily account is not an owner

**Status:** Accepted — amends 0045 (org memberships, teams), 0048 (who bypasses)
**Date:** 2026-12-15

## Context

`michaeldcanady` was the org's only owner and was used day to day, so every
session had full owner rights: org and repo Settings, and the `main` ruleset
bypass (ADR-0048). The goal is push and pull access to every repo without
Settings access, plus a way to escalate when needed.

GitHub has no read-only owner role. Custom organization and repository roles
need Enterprise Cloud, and the org is on the free plan. Every org needs at
least one owner, and a GitHub App can't be one.

## Decision

- `michaeldcanady-admin` is a second account, declared in `org.tf` as an org
  owner (`github_membership.break_glass`). Credentials are held offline, with
  a hardware security key. It isn't used day to day.
- `default_repository_permission` stays `read`. Push access comes from the
  `engineering` team (`teams.tf`): it has `push` on every repo module, and
  the daily account is a member. A new repo module must be added to
  `local.engineering_repositories`. Nothing checks this automatically.
  This amends ADR-0045's "no teams until a second person joins".
- Once `michaeldcanady-admin` has accepted its invitation, a separate PR
  demotes `michaeldcanady` to `member`. The two changes aren't in one apply,
  so the org always has an accepted owner.
- To escalate, open a plan-gated PR that sets the daily account's role to
  `admin`, then open a second PR to revert it. Use the break-glass account
  only when the pipeline can't run that PR.
- Direct admin grants for the daily account on individual repos are removed
  by hand (`pkg-linux` had one), because Terraform doesn't manage
  collaborators. The drift plan can't see them, so check
  `repos/<repo>/collaborators?affiliation=direct` after creating a repo.

## Alternatives considered

- **`default_repository_permission = "write"`.** Rejected: it gives every
  current and future member push access to every repo.
- **Custom "read settings" roles.** Not available on the free plan.

## Consequences

- After the demotion, the ruleset bypass in ADR-0048 applies only to the
  break-glass account. The daily account is bound by the required `Plan`
  check like everyone else, which covers most of what #140 asked for.
- The Terraform App's org Members permission can now change owners, so a
  merged PR can grant admin. The `production` approval gate is the backstop.
