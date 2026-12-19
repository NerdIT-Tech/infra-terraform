# ADR-0004: Each repo gets its own OIDC-trusted plan and apply roles

**Status:** Accepted

## Decision

- CI reaches AWS through GitHub Actions OIDC only, never static keys.
- Every Terraform repo gets its own role pair from `modules/aws/tf-iams`: a
  read-only `<repo>-plan` role and a read-write `<repo>-apply` role, each
  scoped to that repo's state keys and that repo's OIDC subject. Never a
  shared pair, never a list of repos in one trust policy.
- Subject patterns use `@*` after the org and repo names
  (`repo:NerdIT-Tech@*/<repo>@*:...`), because this org issues immutable
  subject claims.
- Only the `apply` job declares an environment (`production` by default).
  The plan trust matches `pull_request` and the push refs; it matches an
  environment only when a repo's plan job declares one (`plan_environment`).
- infra-terraform's apply role may create and change other repos'
  `*-plan`/`*-apply` roles. An explicit `DenySelfModification` statement
  stops it from changing its own or its plan role. `tf-iams` builds this
  grant as its `manager_grant` output, and `trust-root.tf` attaches it to
  infra-terraform's own pair.

## Why

A shared role lets one repo's PR read or write another repo's state. Giving a
plan job the apply environment would give it the apply role's subject.

## Rejected alternatives

- **One role pair for several repos:** no isolation between them.
- **Session tags to scope a shared role:** harder to write and audit than a
  role pair per repo.
- **Hardcoded numeric org and repo IDs in the subject:** opaque to readers.
- **Turn off immutable subject claims:** weakens the org's rename protection.

## Tripwires

- Giving any job `environment: production` changes its OIDC subject to the
  apply role's. Check both trust policies first.
- The apply trust matches the environment, not the branch. infra-terraform's
  `production` environment allows deployments from `main` only
  (`repositories.tf`). Removing that branch policy lets a job on any branch
  assume the apply role. gitops's `homelab-plan` and `homelab-apply`
  environments carry the same `main`-only policy for the same reason.
- If a workflow's environment name or plan trigger branches change, the role
  config must change in the same PR.
  `.github/scripts/check-oidc-trust-contract.py`, in the `guards`
  workflow, checks infra-terraform's own roles against its workflows. Other repos' roles aren't checked.
  infra-terraform's own trust change still needs a hand-apply of
  `trust-root.tf` (ADR-0003).
- Any new OIDC trust policy in this org needs the `@*` wildcards.
- `DenySelfModification` is a security invariant. Keep it whenever the
  apply role's IAM policy changes. `modules/aws/tf-iams/tests` pins it;
  review a PR that edits those tests as closely as a `trust-root.tf` change.
- The `*-plan`/`*-apply` globs are `tf-iams`' `role_name_globs`, and
  `manager_grant` is scoped to them. Changing the naming convention changes
  what the apply role can manage.
- `manager_grant` reads the account ID from `oidc_provider_arn`. A role can
  trust only an OIDC provider in its own account, so the two always match.
- The apply role's IAM scope covers more than `*-plan`/`*-apply`. It also
  manages the operator user and read-only role, on the exact ARNs in
  `read-only-access`' `manager_grant` output (ADR-0011).
- Two repos pointed at the same state key share state again.
