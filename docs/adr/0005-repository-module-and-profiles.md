# ADR-0005: Every repo and org object is declared; one module call per repo

**Status:** Accepted

## Decision

- Every managed repo, infra-terraform included, is exactly one `module` block
  in `repositories.tf` calling `modules/github-repository`. Never a bare
  `github_repository` resource. infra-terraform goes through the same
  plan-gated pipeline as every other repo.
- The module's `profile` (`standard`, `adopted_legacy`, `terraform_iac`)
  sets merge, wiki, auto-init and protection policy. A call site overrides
  only what differs, through the `policy` object.
- Default-branch protection is a `github_repository_ruleset`, not classic
  branch protection.
- A repo with CI sets the module's optional `ci` object. The module then owns
  its AWS role pair (ADR-0004) and its `TF_AWS_*_ROLE_ARN` Actions variables.
- Org settings, memberships, teams, environments and Actions variables are
  declared too. The scheduled `terraform-drift.yml` opens an issue when live
  state differs from the config.

## Why

Copied resource blocks drift apart, and undeclared objects drift without
anyone noticing.

## Rejected alternatives

- **Hand-managed infra-terraform repo settings, or a separate bootstrap:**
  that's how its settings drifted.
- **One boolean per concern instead of profiles:** combinations multiply.
- **Wrapper modules per repo shape:** more layers and `moved` blocks.

## Tripwires

- Changing a profile or module default changes every repo using it. Check the
  plan for each. `terraform -chdir=modules/github-repository test` pins the
  profiles.
- Add a profile only when two repos share a shape. A one-off is an override.
- A new repo module must be added to `local.engineering_repositories` in
  `teams.tf`, or the daily account can't push to it. Nothing checks this.
- Some objects stay hand-managed: secret values, the GitHub App (ADR-0001),
  the org's two-factor requirement, direct collaborators, and some
  environment-level variables. Expected secret names are checked by
  `.github/scripts/check-secret-names.sh`.
- Renaming a module block needs a `moved` block, or the destroy gate fires
  (ADR-0006).
