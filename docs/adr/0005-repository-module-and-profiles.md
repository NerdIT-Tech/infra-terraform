# ADR-0005: Every repo and org object is declared; one list entry per repo

**Status:** Accepted

## Decision

- Every managed repo, infra-terraform included, is exactly one entry in
  `local.repositories`, the repository list in `repositories.tf`. The entry's
  key is the repository name, and its value holds the module arguments. One
  `module "repository"` call with `for_each` over the list calls
  `modules/github-repository` once per entry. Never a bare
  `github_repository` resource. infra-terraform goes through the same
  plan-gated pipeline as every other repo.
- Everything else that covers every repo derives from the list: the
  engineering team's grants (`teams.tf`) and the `ci_role_arns` output.
- The module's `profile` (`standard`, `adopted_legacy`, `terraform_iac`)
  sets merge, wiki, auto-init and protection policy. An entry overrides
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
anyone noticing. Hand-kept lists of repos drift from the repos themselves; one
list that everything reads can't.

## Rejected alternatives

- **Hand-managed infra-terraform repo settings, or a separate bootstrap:**
  that's how its settings drifted.
- **One boolean per concern instead of profiles:** combinations multiply.
- **Wrapper modules per repo shape:** more layers and `moved` blocks.
- **One `module` block per repo:** the team grants and the `ci_role_arns`
  output each needed a hand-kept copy of the repo list, and nothing checked
  that the copies matched.

## Tripwires

- Changing a profile or module default changes every repo using it. Check the
  plan for each. `terraform -chdir=modules/github-repository test` pins the
  profiles.
- Add a profile only when two repos share a shape. A one-off is an override.
- An entry's omitted arguments pass null, and the module's defaulted
  variables are `nullable = false`, so null means the default. A new module
  variable needs `nullable = false` if it has a default, a `lookup()` line in
  `module "repository"`, and a name in `local.repository_arguments`. A
  precondition on `ci_role_arns` fails the plan when an entry sets an
  argument outside that list.
- Some objects stay hand-managed: secret values, the GitHub App (ADR-0001),
  the org's two-factor requirement, direct collaborators, and some
  environment-level variables. Expected secret names are checked by
  `.github/scripts/check-secret-names.sh`.
- A list entry's key is its state address (`module.repository["<name>"]`).
  Renaming a key moves state and needs a `moved` block. If you forget it, the
  destroy gate fails the plan (ADR-0006).
