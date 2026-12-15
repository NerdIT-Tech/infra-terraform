# ADR-0026: Merge bootstrap/ into the main config and state

**Status:** Accepted — supersedes the separate-state parts of 0010 and 0019
**Date:** 2026-12-15

## Context

ADR-0010 kept the state bucket, the GitHub OIDC provider and
`infra-terraform`'s own plan/apply roles in a separate `bootstrap/` config,
applied by hand, with its own state at `bootstrap/terraform.tfstate`. CI
roles had no access to that key. In practice that meant two states in one
bucket, two `terraform init` flows, and no PR plan or drift signal at all for
the bucket and role pair everything else depends on.

## Decision

- `bootstrap/` is deleted. Its resources live in `state-backend.tf` in the
  root config and share the root state (`terraform.tfstate`). Resource
  addresses: `aws_s3_bucket*.terraform_state`,
  `aws_iam_openid_connect_provider.github_actions` (no `count`),
  `aws_iam_role.infra_terraform_{plan,apply}`, and their inline policies.
- The state bucket has `lifecycle { prevent_destroy = true }`.
- The plan role gains read-only access to the bucket's configuration and the
  OIDC provider (`plan_reads_state_backend`) so every plan can refresh them.
- The apply role gains **nothing**. It still can't modify the bucket, the
  OIDC provider, or its own and the plan role's IAM
  (`DenySelfModification`). Changes to `state-backend.tf` resources are
  applied by hand with admin credentials against the same backend.

## Alternatives considered

- **Keep two states** — the status quo; rejected, see Context.
- **Merge and let CI apply everything** — rejected: it would let a merged PR
  rewrite the roles and bucket policy that bound CI itself, which ADR-0019's
  `DenySelfModification` exists to prevent.

## Consequences

- A PR that changes `state-backend.tf` resources plans successfully but its
  apply job fails with `AccessDenied`. That is the intended guard, not a bug;
  apply locally after review.
- `s3:ListBucket` on the bucket is now unconditional for the plan role (the
  bucket refresh's `HeadBucket` needs it), so it can list — not read — other
  repos' state key names.
- Changing a role in `state-backend.tf` that CI itself assumes is a
  hand-applied change and can lock CI out if wrong; keep a working admin
  session open while applying.
- `.terraform.lock.hcl` and Dependabot no longer track a second directory.
