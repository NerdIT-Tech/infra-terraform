# ADR-0028: Hand-applied resources live in `trust-root.tf`

**Status:** Accepted — amends 0026 and 0027 (file name only)
**Date:** 2026-12-15

## Context

ADR-0026 put the state bucket, the OIDC provider and infra-terraform's own
role pair in `state-backend.tf`, and ADR-0027 added the module call there.
Which resources CI cannot apply was knowable only from ADR-0026 and the IAM
policies. A reviewer saw a green plan for a change that could not apply.
The name `state-backend.tf` also undersold the file: it holds the roles and
the self-modification guard, not just the backend.

## Decision

- `state-backend.tf` is renamed `trust-root.tf`. Same root module, same
  state: no resource address changes, no `moved` blocks, zero plan diff.
- The file starts with a header that states the rule (everything CI's own
  credentials or state depend on lives here and nowhere else), lists what
  is inside, and says why CI cannot apply it and what a reviewer should
  expect (green plan, `AccessDenied` at apply).
- Resources that CI applies (`repositories.tf`, `ci-roles.tf`,
  `github-app-installations.tf`) must not be added to this file.
- Where ADR-0026 and ADR-0027 say `state-backend.tf`, read `trust-root.tf`.
  Their text is left as written.

## Alternatives considered

- **A `modules/trust-root` module** — rejected: it needs a `moved` block
  for every resource and for the nested module, and it adds no enforcement
  beyond what a named file gives. Files in the root module are enough.
- **Keep the name `state-backend.tf`, add only a header** — rejected: the
  name hides that the file also holds IAM roles and `DenySelfModification`.
- **Split into several files** — rejected: the resources reference each
  other, and one file is one place to look for the boundary.

## Consequences

- If you add a resource that CI's apply role must not be able to change,
  add it to `trust-root.tf`. If CI should apply it, keep it out.
- The `.github/` workflows may still say `state-backend.tf` in comments;
  those are stale names only, with no behavior change.
