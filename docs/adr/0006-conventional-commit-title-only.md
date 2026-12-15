# ADR-0006: Lint PR titles against Conventional Commits, not every commit

**Status:** Accepted
**Date:** 2026-07-19

## Context

Wanting commit history to be machine-parseable (for changelogs, semantic
versioning, or just readability) means enforcing some convention on commit
messages. The two obvious granularities are: lint every commit on a
branch, or lint just the PR title.

## Decision

`conventional-commits.yml` lints only the **PR title** against
[Conventional Commits](https://www.conventionalcommits.org/) (`feat:`,
`fix:`, `chore:`, etc.) via `amannn/action-semantic-pull-request`, on
`pull_request` (originally `pull_request_target`; see the amendment below).
Individual commits within a branch are never linted.

## Alternatives considered

- **Lint every commit** — catches messy intermediate commits, but punishes
  normal WIP history (`wip`, `fix typo`, `address review comments`) that's
  perfectly fine to have mid-review. Rejected as unnecessarily strict for
  how this repo's contributors actually work.

## Consequences

- Since ADR-0008 moved this repo to **squash-merge only**, the linted PR
  title *becomes* the actual commit message that lands on `main` (as long
  as GitHub's default squash commit message is configured to use the PR
  title — see ADR-0008's consequences). Title-only linting was already the
  right call under merge-commit merges, but under squash it goes from
  "linting the summary" to "linting the literal thing that ends up in
  history" — the same rule now does double duty.
- `Dependabot`'s own PRs must produce titles that pass this check too —
  that's why `.github/dependabot.yml` sets a `commit-message.prefix`
  (`chore`/`ci`) per ecosystem rather than leaving Dependabot's default
  titles as-is. That prefix plus `include: "scope"` yields titles like
  `chore(deps): bump hashicorp/aws from 6.57.1 to 6.59.0` — conventional in
  type/scope, but the subject can never begin with the issue reference
  (`#N`) the `subjectPattern` lens for human PRs requires, because a
  dependency bump has no associated issue. Rather than weaken that rule for
  everyone, the local `semantic-pull-request` action waives *only* the
  `#N`-subject requirement for any PR carrying a `no-issue-required` label
  (Dependabot adds it to its own PRs via `.github/dependabot.yml`); the
  type and scope checks still apply identically to those PRs. Any human PR
  that genuinely can't reference an issue can opt in to the same label, but
  this is the exception, not the default.
- ~~Because this runs on `pull_request_target`, the workflow file itself is
  read from `main`, not from the PR branch — a PR can't alter or disable
  this check on itself.~~ Superseded by the amendment below.

## Amendment (2026-12-15): run on `pull_request`, not `pull_request_target`

GitHub now blocks `pull_request_target` by default on public repositories.
Every Conventional Commits run ended in `startup_failure`, so the required
`Lint PR title` check stayed "Expected" and never completed. The workflow
now uses `pull_request`.

- **Why not an Actions event policy that allows the event:** the
  `integrations/github` provider (6.13.0) has no resource for Actions
  policies, so the policy could only be created by hand, outside Terraform.
  This repo manages repository settings with Terraform.
- **What this changes:** the workflow file is read from the PR's merge
  commit, so a PR can edit `conventional-commits.yml` and change the check
  on itself. The `main` ruleset and the admin-bypass rules in ADR-0048
  still gate every merge.
- **Read-only tokens:** Dependabot and fork PRs get a read-only
  `GITHUB_TOKEN` under `pull_request`, so the sticky comment on a bad title
  can't be posted for them. The check still fails and shows the reason in
  the job log.
