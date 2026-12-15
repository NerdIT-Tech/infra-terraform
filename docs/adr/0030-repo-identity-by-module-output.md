# ADR-0030: Repository identity is referenced through module outputs, not name strings

**Status:** Accepted — extends 0009, 0020, 0022; refined by [0031](0031-ci-role-config-is-a-local.md)
**Date:** 2026-12-15

## Context

A repository's name was restated as a plain string in several places: the
`module` block in `repositories.tf`, the key of `var.ci_repositories`, and
the `repositories` list of an App installation block. Terraform could not
see the links, so a rename or typo in one place drifted silently. The one
App installation block that existed (`factory_app`) also needed a
hand-written `depends_on = [module.software_factory]`. That block was
removed in #157 (ADR-0022), so the CI-roles link is the one still in use;
the App-list rule below applies to any future block.

## Decision

- `modules/github-repository` outputs `name`.
- An App installation block's `repositories` lists `module.<repo>.name`,
  not strings, so the reference orders the grant after the repo and no
  hand-written `depends_on` is needed. ADR-0022's authoritative-set
  semantics are unchanged. No such block exists today.
- `ci-roles.tf` has `local.ci_capable_repos`, a map from CI key to
  `module.<repo>.name`. `module.ci_roles` takes `repo_name` from it. A key in
  `var.ci_repositories` with no entry fails the plan with "Invalid index".
- `var.ci_repositories` stays keyed by repo name, so `module.ci_roles`
  addresses and the `ci_role_arns` output are unchanged. No resource
  addresses moved; no `moved` blocks.

## Alternatives considered

- **A registry map and `for_each` over every repo** — would change the
  address of all 18 repo modules and need `moved` blocks.
- **A `check` block comparing keys to repo names** — only warns outside
  tests; the index lookup fails the plan.
- **Derive the CI key set from module outputs** — the key set must be known
  at plan time and the role settings still need per-repo input.

## Consequences

- Adding a repo with CI roles: add its module (`repositories.tf`), one
  line in `local.ci_capable_repos`, and one `var.ci_repositories` entry.
  Each reference now fails the plan if it is wrong.
- A `var.ci_repositories` key is a CI role-pair name. Renaming a repo
  renames its roles (destroy/create); it does not drift silently.
- ci-roles stay CI-applied; the hand-applied trust-root file (ADR-0026) is
  untouched.
- The `name` output is pinned by `terraform -chdir=modules/github-repository
  test`. A root-level `terraform test` is not used: mock providers cannot
  satisfy the `import` blocks in `imports.tf` or the IAM policy JSON.
