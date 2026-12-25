# ADR-0001: Terraform authenticates to GitHub as a GitHub App

**Status:** Accepted

## Decision

- The `github` provider authenticates as a GitHub App installed on the
  `NerdIT-Tech` org. `GITHUB_APP_ID`, `GITHUB_APP_INSTALLATION_ID` and
  `GITHUB_APP_PEM_FILE` come from the environment.
- `providers.tf` has no `app_auth` block. Credentials never appear in `.tf`,
  `.tfvars` or state.
- The App gets only the permissions a managed resource type needs. Today:
  Administration, Contents, Metadata, Environments, Actions variables, Pages,
  organization Administration, Members, and Self-hosted runners.
- The App, its permissions and its installation's repository access are
  managed by hand in the GitHub UI, not by Terraform.

## Why

A personal access token ties CI to one person's account and breaks when that
person leaves or the token is revoked. An App is an org-level identity with
explicit, narrow permissions.

## Rejected alternatives

- **Personal access token:** tied to a person.
- **Fine-grained PAT on a bot account:** still an account to provision,
  rotate and keep alive.

## Tripwires

- A new resource type usually needs a wider App permission, granted by hand
  in the GitHub UI before the PR that adds it is applied. Otherwise the apply
  fails with 403.
- `TF_GITHUB_APP_PEM` holds the private key **base64-encoded**. A raw
  multi-line PEM gets its newlines mangled ("no decodeable PEM data found").
- The App's credentials are repo-level Actions secrets and variables, not
  environment-scoped. See ADR-0004 for why plan jobs declare no environment.
- With org Members permission, a merged PR can change org owners. The
  `production` approval gate (ADR-0002) is the backstop.
