# ADR-0043: Delete the uncalled `github-app-installation` module

**Status:** Accepted — supersedes 0022
**Date:** 2026-12-15

## Context

ADR-0022 added `modules/github-app-installation`, wrapping the authoritative
`github_app_installation_repositories` resource. Its 2026-12-15 update
recorded that the underlying API (`GET /user/installations/{id}/repositories`)
is user-to-server only. CI authenticates as an App installation, so every
apply gets `403 Resource not accessible by integration`. The only caller
(`module.factory_app`) was removed, leaving no callers and a commented-out
example in `github-app-installations.tf`.

The module is authoritative over an installation's repository list. A partial
list pointed at the installation of Terraform's own App would remove this
repo's own access.

## Decision

Delete `modules/github-app-installation` and `github-app-installations.tf`.
App installation repository access is managed by hand in the GitHub UI.

## Alternatives considered

- Keep the module and add a guard that rejects Terraform's own installation
  ID. Rejected: the module still can't run from CI, so the guard protects
  code nobody can use.

## Consequences

- A replacement needs a user token (a classic PAT with `repo`) passed through
  an aliased `github` provider, and a design that doesn't prune the
  Terraform App's own installation. Design it when a need exists.
- ADR-0028 still lists `github-app-installations.tf`; its text is not
  rewritten, and the file no longer exists.
- Every `versions.tf` now declares `required_version = "~> 1.10"`, matching
  the CI pin (1.10.5) and the S3 lockfile requirement (ADR-0010).
