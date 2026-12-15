# ADR-0044: infra-terraform's OIDC trust facts are checked against its workflows offline

**Status:** Accepted — extends 0039, 0012, 0018, 0036
**Date:** 2026-12-15

## Context

The workflow-to-Terraform contract was pinned in one direction only. ADR-0039
checks the `terraform_iac` profile's required status checks against job names.
The OIDC trust facts were not checked at all. `trust-root.tf` states only the
two required tf-iams keys, so `apply_environment` (`"production"`) and
`plan_refs` (`["main"]`) come from `config_defaults` in
`modules/aws/tf-iams/main.tf`. Those values restate what the workflows
declare: the `apply` job in `terraform-apply.yml` has `environment: production`,
and its `plan` job runs on push to `main`. Renaming either side fails only at
runtime, as an STS `AssumeRoleWithWebIdentity` denial, after merge.

## Decision

- **Check-name half: unchanged.** ADR-0039 stands as settled. This ADR does
  not revisit it or `check-required-checks.py`.
- **New check.** `.github/scripts/check-oidc-trust-contract.py` reads the
  `infra_terraform_roles` module's `config` in `trust-root.tf`, overlays it on
  `config_defaults`, and fails unless:
  - `apply_environment` equals the `environment:` of job `apply` in
    `terraform-apply.yml`;
  - `plan_refs` equals the push `branches:` of `terraform-apply.yml` (the
    trigger of its `plan` job);
  - `plan_environment` equals the `environment:` of job `plan` (null when it
    declares none, ADR-0012).
  The `oidc-trust-contract.yml` workflow runs it and its table test
  (`test_check_oidc_trust_contract.py`) on PRs touching those files. Its job is
  not a required check, so no gating changes.
- **Not single-sourced.** Terraform could `yamldecode(file(...))` the workflow,
  but that means editing hand-applied `trust-root.tf` (ADR-0026/0028) and
  coupling IAM trust to YAML parsing quirks (`on:` and `environment:` forms).
  The check gives the same protection with no change to the trust root.
- **Scope of the profile's checks.** The `terraform_iac` profile is applied to
  other repos (for example `homeassistant-iac`), but `check-required-checks.py`
  verifies `Plan` and `Lint PR title` only against THIS repo's workflows.
  - Guaranteed: the names are not stale for infra-terraform, and renaming a job
    here fails the PR.
  - Not guaranteed: that any other repo's workflows have jobs with those names.
    A repo that lacks one gets a required check that never reports. Its
    workflows live elsewhere and are not read here.

## Alternatives considered

- **`yamldecode` in Terraform.** Rejected, see above.
- **Cross-repo check via the GitHub API.** Rejected: needs credentials and
  network in a PR check; ADR-0039 chose offline.

## Consequences

- Changing the `production` environment name, the plan trigger branches, or
  the tf-iams defaults requires updating the other side in the same PR, and the
  new trust still needs a hand-apply of `trust-root.tf`.
- The check does not compare the `pull_request` trust shape, which is always
  trusted, nor other repos' role pairs (generated from their own module inputs).
- The parsers are small and exit 2 if the layout stops matching.
