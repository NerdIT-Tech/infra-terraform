# ADR-0009: Squash-merge only, so the linted PR title is the commit

**Status:** Accepted

## Decision

- Repos on the `standard` and `terraform_iac` profiles allow squash merges
  only. infra-terraform's default squash commit message is the **PR title**,
  set by hand in Settings → General → Pull Requests (Terraform doesn't
  manage it).
- `conventional-commits.yml` lints the PR title against Conventional
  Commits. Individual commits on a branch are never linted.
- A human PR title's subject must start with an issue reference (`#N`). The
  `no-issue-required` label waives only that rule. Dependabot adds the label
  to its own PRs.
- The workflow runs on `pull_request`, not `pull_request_target`.

## Why

Under squash merging, the PR title becomes the commit on `main`. Linting the
title lints history without punishing work-in-progress commits on a branch.

## Rejected alternatives

- **Lint every commit:** punishes normal mid-review history.
- **Merge commits or rebase merging:** no single canonical message to lint.
- **`pull_request_target`:** GitHub blocks it by default on public repos, so
  the required check never completed. An Actions policy allowing it can't be
  managed in Terraform.

## Tripwires

- Under `pull_request`, a PR can edit `conventional-commits.yml` and change
  its own check. The `main` ruleset still gates the merge.
- Dependabot and fork PRs get a read-only token, so the sticky comment on a
  bad title can't be posted for them. The job log still shows the reason.
- Dependabot titles depend on `commit-message.prefix` in
  `.github/dependabot.yml`.
