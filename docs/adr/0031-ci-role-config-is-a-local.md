# ADR-0031: CI role-pair configuration is a local in `ci-roles.tf`, not a variable

**Status:** Accepted — refines 0020, 0030
**Date:** 2026-12-15

## Context

A repo got a CI role pair through three places: its `module` block in
`repositories.tf`, `local.ci_capable_repos` in `ci-roles.tf` (a pass-through
map from key to `module.<repo>.name`, added by ADR-0030 so a key typo fails
the plan), and `var.ci_repositories` in `variables.tf`. The variable was a
single-entry map whose `default` held the real configuration and whose
description ran about 25 lines.

ADR-0020 made it a variable so a consumer could override it. That never
happened: no `terraform.tfvars` or CI input sets it, so the default is the
only value. It was configuration shaped like an input, and
`ci_capable_repos` existed only to turn a key typo into "Invalid index".
Reopening ADR-0020/0030 is justified because the overridability that
motivated the variable was unused, not because the role design changed.

## Decision

- Delete `var.ci_repositories` and `local.ci_capable_repos`.
- `ci-roles.tf` holds one `local.ci_repositories` map. Each entry sets
  `repo_name = module.<repo>.name` plus the role settings. The comments on
  gitops state keys and the `homelab` environment sit next to the data.
- `module.ci_roles` keeps `for_each` over the same keys (`gitops`), so
  resource addresses and the `ci_role_arns` output are unchanged. No `moved`
  blocks.
- Optional fields are read with `lookup()` and defaults that mirror
  `modules/aws/tf-iams`, so entries list only what they override.

## Alternatives considered

- **Keep the variable** — keeps an override path nobody uses and the
  duplicated registration.
- **Inline `repo_name` in the variable default** — a variable default cannot
  reference `module.<repo>.name`.
- **Complete objects with `optional()` in a typed local** — locals have no
  type constraints, so `lookup()` is the available form.

## Consequences

- Adding a repo with CI roles: add its module (`repositories.tf`) and one
  entry in `local.ci_repositories`. A wrong `module.<repo>` reference fails
  the plan.
- The `lookup()` defaults duplicate the module's defaults. If the module's
  defaults change, update `ci-roles.tf` too.
- ADR-0030's other rules (module `name` output, App `repositories` lists)
  stand. Its `ci_capable_repos` and `var.ci_repositories` references are
  historical.
- If per-environment overrides are ever needed, reintroduce a variable then.
