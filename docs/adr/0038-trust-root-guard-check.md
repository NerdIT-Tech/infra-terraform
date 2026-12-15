# ADR-0038: An offline check guards the `trust-root.tf` file boundary

**Status:** Accepted — extends 0028
**Date:** 2026-12-15

## Context

ADR-0028 states the rule in a header comment: everything CI's own
credentials or state depend on lives in `trust-root.tf` and nowhere else,
and CI-applied resources are not added there. The IAM `DenySelfModification`
guard (ADR-0019, ADR-0026) stops CI changing its own roles. It does not
cover the state bucket and its policy, versioning, SSE and public-access
block, the GitHub OIDC provider, or `module.infra_terraform_roles` being
declared in another file, where CI could apply them. Nothing stopped an
unrelated CI-applied resource being added to `trust-root.tf` either. Review
was the only check.

## Decision

- `.github/scripts/trust-root-guard.py` reads the root module's `*.tf`
  files, with no cloud credentials, and fails if an allowlisted trust-root
  address (or any `aws_s3_bucket*` or `aws_iam_openid_connect_provider`
  resource) is declared outside `trust-root.tf`, if `trust-root.tf` declares
  a resource or module that is not allowlisted, or if an allowlisted address
  is missing from it.
- The allowlist is `TRUST_ROOT_ADDRESSES` at the top of the script. Editing
  it is the explicit, reviewed act of moving the boundary, and goes with a
  hand-applied change to `trust-root.tf`.
- `.github/workflows/trust-root-guard.yml` runs the script's self-test
  (positive and negative fixtures in `.github/scripts/testdata/`) and then
  the check on pull requests that touch `*.tf` or the guard itself.
- The required-check list is unchanged. The check is advisory until its job
  (`Trust root boundary`) is added to the `terraform_iac` profile's
  `required_status_checks`; do that in a separate change once it has run
  cleanly.
- `trust-root.tf` is not edited by this change.

## Alternatives considered

- **Header comment only (status quo)** — rejected: a wrong placement shows
  a green plan and fails only at apply, or not at all for a resource that
  CI can legitimately apply.
- **Parse `terraform show -json` or plan output** — rejected: needs
  credentials and state, which is what the guard is meant to avoid.
- **A CODEOWNERS entry for `trust-root.tf`** — complementary, but it does
  not catch the trust-root resources being declared in another file.

## Consequences

- Moving a resource into or out of `trust-root.tf` needs a matching edit of
  `TRUST_ROOT_ADDRESSES`; a deliberate removal trips the "missing" check
  until the allowlist is edited.
- The script matches top-level `resource`/`module` block headers by text. It
  does not see `import`/`removed` blocks or resources inside child modules.
- A PR that edits both the allowlist and `trust-root.tf` passes by design:
  the guard catches accidents, not a reviewer-approved boundary change.
