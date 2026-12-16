# Architecture Decision Records

Each file here records a decision that a future change could break without
knowing about it. `README.md` covers "what" and "how to run it."

## When to write one

Write an ADR only when all three are true:

1. **Hard to reverse:** changing your mind later costs real work or risk.
2. **Surprising without context:** a reader of the code would ask "why this
   way?"
3. **A real trade-off:** there were genuine alternatives, and one was picked
   for specific reasons.

If any one is missing, don't write an ADR. Put the reason in a comment next
to the code it explains, or leave it to the commit message and PR.

## How to keep them

- Start from [`template.md`](template.md) and keep the file under about 60
  lines.
- Edit an ADR in place when its decision changes, so each file always states
  what is true now. Git holds the history; don't write amendment ADRs or
  "superseded by" chains.
- Delete an ADR when its decision no longer applies, and fix the code comments
  that cite it.
- One ADR per topic. If a new decision belongs to an existing topic, add it
  there.

## Index

| # | Title | Status |
|---|-------|--------|
| [0001](0001-github-app-auth.md) | Authenticate to GitHub as a GitHub App, not a PAT | Accepted |
| [0002](0002-local-state-via-actions-cache.md) | Persist Terraform state via the Actions cache, not a remote backend | Superseded by 0010 |
| [0003](0003-plan-gated-apply-pipeline.md) | Gate every apply behind a reviewer-approved, frozen plan artifact | Accepted |
| [0004](0004-reuse-pr-plan-on-merge.md) | Reuse the PR's reviewed plan on merge instead of re-planning | Accepted — amends 0003 |
| [0005](0005-sticky-pr-plan-comment.md) | Sticky, self-deleting PR plan comment | Accepted |
| [0006](0006-conventional-commit-title-only.md) | Lint PR titles against Conventional Commits, not every commit | Accepted |
| [0007](0007-dependabot-scope.md) | Dependabot scoped to terraform, github-actions, devcontainers | Accepted |
| [0008](0008-squash-merge-only.md) | This repo merges PRs via squash-merge only | Accepted |
| [0009](0009-one-module-per-repo.md) | One Terraform module call per managed repository | Accepted — extended by 0029, 0030 |
| [0010](0010-s3-state-backend.md) | Migrate Terraform state to an S3 backend, in this repo | Accepted — supersedes 0002; separate bootstrap state superseded by 0026 |
| [0011](0011-sse-s3-not-kms-for-state-bucket.md) | State bucket uses SSE-S3 (AES256), not SSE-KMS with a customer managed key | Accepted |
| [0012](0012-plan-jobs-drop-production-environment.md) | Plan jobs don't declare `environment: production`; only apply does | Accepted — amends 0010 |
| [0013](0013-oidc-immutable-subject-claims.md) | Tolerate GitHub's immutable OIDC subject claims with `@*` wildcards | Accepted — amends 0010 |
| [0014](0014-topics-not-prefix-for-repo-taxonomy.md) | Tag repo category with GitHub topics, not a name prefix | Accepted |
| [0015](0015-terraform-pr-path-filter-superset.md) | `terraform-pr.yml`'s path filter must be a superset of `terraform-apply.yml`'s | Superseded by 0024 |
| [0016](0016-multi-repo-oidc-trust-shared-state.md) | Multiple repos share one OIDC trust and one state object | Superseded by 0017 |
| [0017](0017-per-repo-oidc-trust-and-state-isolation.md) | Per-repo OIDC trust and state isolation, not a shared role pair | Accepted — supersedes 0016 |
| [0018](0018-plan-role-trusts-optional-repo-environment-claim.md) | Plan/apply role trust names each repo's environment gate, not a hardcoded "production" | Accepted |
| [0019](0019-move-per-repo-ci-roles-out-of-bootstrap.md) | Move per-repo CI IAM role generation out of bootstrap/, into the main repo | Accepted — supersedes 0010, amends 0017; amended by 0020; own role pair moved to state-backend.tf by 0026 |
| [0020](0020-modularize-ci-roles.md) | Modularize per-repo CI IAM role generation into `modules/aws/tf-iams` | Accepted — amends 0019 |
| [0021](0021-migrate-plan-apply-actions-to-shared-repo.md) | Migrate `terraform-pr.yml`/`terraform-apply.yml`'s composite actions to NerdIT-Tech/.github | Accepted |
| [0022](0022-github-app-installation-repo-access.md) | Manage GitHub App installation repository access, not App creation | Superseded by 0043 |
| [0023](0023-manage-infra-terraform-repo-via-normal-pipeline.md) | Manage infra-terraform's own repo via the normal pipeline, not a bootstrap | Accepted — amended by 0046 |
| [0024](0024-plan-runs-on-every-pr.md) | `terraform-pr.yml` runs on every PR so the required `Plan` check always reports | Accepted — supersedes 0015 |
| [0026](0026-merge-bootstrap-into-main-state.md) | Merge bootstrap/ into the main config and state | Accepted |
| [0027](0027-own-ci-roles-via-tf-iams.md) | infra-terraform's own CI role pair uses `modules/aws/tf-iams` | Accepted — amends 0019, 0026 |
| [0028](0028-trust-root-file-structure.md) | Hand-applied resources live in `trust-root.tf` | Accepted — amends 0026, 0027 (file name) |
| [0029](0029-repo-module-owns-policy-via-profiles.md) | The repository module owns org policy via a `profile` argument | Accepted — extends 0009; amended (`allow_auto_merge`) |
| [0030](0030-repo-identity-by-module-output.md) | Repository identity is referenced through module outputs, not name strings | Accepted — extends 0009, 0020, 0022 |
| [0031](0031-ci-role-config-is-a-local.md) | CI role-pair configuration is a local in `ci-roles.tf`, not a variable | Accepted — refines 0020, 0030 |
| [0032](0032-tf-iams-single-role-definition.md) | tf-iams generates plan and apply roles from one definition | Accepted — extends 0020, 0027 |
| [0033](0033-tf-iams-owns-role-naming-and-extra-policies.md) | tf-iams attaches extra policies and owns the role-name convention | Accepted — extends 0027, 0028, 0032 |
| [0034](0034-repo-policy-overrides-as-one-object.md) | Repository policy overrides are one `policy` object variable | Accepted — amends 0029 (variable shape) |
| [0036](0036-tf-iams-typed-inputs.md) | tf-iams takes one `config` object with module-owned defaults | Accepted — extends 0031, 0032, 0033; validation mechanism amended by 0041 |
| [0037](0037-single-terraform-changed-predicate.md) | "Terraform-changing PR" is defined once and checked against the apply paths | Accepted — extends 0015, 0024 |
| [0039](0039-terraform-workflow-session-setup.md) | Workflow session setup stays per job; required check names are tested against job names | Accepted — extends 0010, 0029 |
| [0040](0040-retire-moved-blocks.md) | Accumulated `moved` blocks are retired once every state has applied them | Proposed — extends 0026, 0028, 0032, 0033 |
| [0041](0041-tf-iams-config-keys-derived-from-locals.md) | tf-iams `config` validations derive from the key locals | Accepted — amends 0036 |
| [0042](0042-repo-module-owns-ci-identity.md) | The repository module owns its CI role pair through an optional `ci` object | Accepted — extends 0009, 0030, 0031; reopens 0019/0031 file choice |
| [0043](0043-delete-github-app-installation-module.md) | Delete the uncalled `github-app-installation` module | Accepted — supersedes 0022 |
| [0044](0044-oidc-trust-contract-checked-offline.md) | infra-terraform's OIDC trust facts are checked against its workflows offline | Accepted — extends 0039, 0012, 0018, 0036 |
| [0045](0045-rulesets-replace-branch-protection-and-org-objects.md) | Declare every org object; rulesets replace classic branch protection | Accepted — extends 0023, 0029; amends 0001 |
| [0046](0046-archive-on-destroy-and-plan-destroy-gate.md) | Archive repositories on destroy and gate repository deletes in the plan | Accepted — amends 0023 |
| [0047](0047-separate-concurrency-groups-for-plan-apply-drift.md) | Plan, apply and drift run in separate concurrency groups | Accepted — amends 0010, 0039 |
| [0048](0048-keep-admin-bypass-on-infra-terraform-main.md) | Keep the organization-admin bypass on infra-terraform's `main` | Accepted — extends 0045, 0023 |
| [0049](0049-break-glass-owner-account.md) | A break-glass owner account; the daily account is not an owner | Accepted — amends 0045 (teams), 0048 |
