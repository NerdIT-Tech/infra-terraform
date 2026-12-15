# ADR-0042: The repository module owns its CI role pair through an optional `ci` object

**Status:** Accepted — extends 0009, 0030, 0031; reopens 0019/0031's separate-file choice; `ci` shape refined by [0050](0050-repo-ci-takes-shared-trust-and-validates-environments.md) (one `trust` value replaces the three wiring fields; CI environments must be declared)
**Date:** 2026-12-15

## Context

Making a repo CI-capable took edits in three root files: its module block in
`repositories.tf`, an entry in `local.ci_repositories` plus a `module
"ci_roles"` for_each in `ci-roles.tf` (ADR-0019, ADR-0031), and the
`ci_role_arns` output. The entry had to repeat `repo_name =
module.<repo>.name` (ADR-0030) to keep the role pair tied to the repo. The
repo and its CI identity are one concept split across files.

ADR-0019 put roles in their own file because they were created out of a
bootstrap; ADR-0031 kept that file and made the config a local. Neither
weighed the repository module owning the pair. With `modules/github-repository`
already the owner of per-repo policy (ADR-0029), the separate file now only
adds indirection.

## Decision

- `modules/github-repository` takes an optional `ci` object: `github_owner`,
  `oidc_provider_arn`, `state_bucket_arn`, and `config` (the
  `modules/aws/tf-iams` `config` without `repo_name`). Default `null`.
- When set, `module "ci"` (`count = var.ci == null ? 0 : 1`) calls
  `modules/aws/tf-iams` with `repo_name = github_repository.this.name`. A
  `repo_name` inside `ci.config` fails validation. tf-iams still validates and
  defaults `config` (ADR-0036).
- The module outputs `ci_role_arns` (`{ plan, apply }`, or `null`).
- `ci-roles.tf` is deleted. gitops sets `ci` in `repositories.tf`. A `moved`
  block maps `module.ci_roles["gitops"]` to `module.gitops.module.ci[0]`, so
  the plan shows no IAM role create/destroy.
- Root `ci_role_arns` keeps its shape (`ci_role_arns["gitops"].plan/.apply`),
  now built from `module.gitops.ci_role_arns`. A repo that gains `ci` is added
  to that map in `outputs.tf`.
- `trust-root.tf` is untouched. infra-terraform's own roles stay hand-applied
  (ADR-0028) and are not migrated.
- No `github_actions_variable` resources. The GitHub App's Actions-variables
  permission is unverified, and a failing apply would block every PR. The ARNs
  are outputs; copying them into the repo's `TF_AWS_PLAN_ROLE_ARN`/
  `TF_AWS_APPLY_ROLE_ARN` variables stays manual. Follow-up: verify the
  permission, then set them from `module.ci_role_arns`.

## Alternatives considered

- **Keep `ci-roles.tf`** — three-file edits and a repeated identity wiring.
- **Typed `ci` object including every config field** — duplicates tf-iams'
  defaults and unknown-key validation (ADR-0036); `config = any` defers to it.
- **Manage Actions variables now** — rejected, see Decision.

## Consequences

- Adding a CI-capable repo is one module block plus one `outputs.tf` line.
- `modules/github-repository` now requires the `aws` provider; the root's
  default `aws` provider is inherited. Repos without `ci` plan with zero diff.
- Wiring (`github_owner`, ARNs) is repeated per `ci` caller.
- The `moved` block can be removed once applied everywhere.
- Real `terraform plan` was not run when this was written (no credentials).
  Check the plan shows 0 IAM role create/destroy, only moves.
