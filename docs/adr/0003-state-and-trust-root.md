# ADR-0003: State lives in S3; the trust root is hand-applied

**Status:** Accepted

## Decision

- State is in an S3 bucket with native lockfile locking (`use_lockfile`,
  OpenTofu >= 1.10), no DynamoDB table. The backend is partially
  configured with `-backend-config` at `tofu init`.
- The bucket is shared by every repo, each under its own state key.
- Everything CI's own credentials or state depend on lives in
  `trust-root.tf`, and nothing else does: the bucket and its policies, the
  GitHub OIDC provider, and infra-terraform's own plan/apply role pair.
- CI cannot apply `trust-root.tf`. An admin applies it by hand, after review,
  against the same backend.
- The bucket uses SSE-S3 (`AES256`), not SSE-KMS. The Trivy finding
  `AWS-0132` is suppressed inline.

## Why

If CI could apply the trust root, a merged PR could rewrite the roles, trust
policies and bucket policy that bound CI. SSE-KMS would add a key and a third
policy surface to keep in step with the IAM roles. The bucket already
enforces TLS, blocks public access, and holds no secrets.

## Rejected alternatives

- **Actions cache for state:** evicted unpredictably, no locking.
- **A separate bootstrap config or repo:** a second state and CI wiring with
  no safety gain over a hand-applied file in the same state.
- **Let CI apply everything:** CI could widen its own permissions.
- **SSE-KMS with a customer managed key:** extra resources and policies for
  data that isn't secret.

## Tripwires

- A PR that changes `trust-root.tf` shows a green plan and then fails at
  apply with `AccessDenied`. That's intended. Apply it by hand, keeping an
  admin session open: a wrong change to a role CI assumes can lock CI out.
- If CI's apply role must not be able to change a resource, put it in
  `trust-root.tf`. If CI should apply it, keep it out.
- The bucket has `prevent_destroy`. Retiring it takes a separate, reviewed
  change.
- If the bucket ever holds state with sensitive values, revisit SSE-KMS and
  OpenTofu's state encryption. State encryption stays off until then: the
  bucket already encrypts at rest, and encrypted state would block the way
  back to Terraform (ADR-0013).
- The plan role can list (not read) every repo's state key names.
