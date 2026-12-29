# ADR-0009: Squash-merge only, so the linted PR title is the commit

**Status:** Accepted

## Decision

- Repos on the `standard` and `terraform_iac` profiles allow squash merges
  only.
- infra-terraform and `devcontainer-features` use the **PR title** as the
  default squash commit title. Terraform manages the setting through
  `policy.squash_merge_commit_title`. Every profile keeps GitHub's default,
  `COMMIT_OR_PR_TITLE`, so another repo has to opt in.
- `conventional-commits.yml` lints the PR title against Conventional
  Commits. Individual commits on a branch are never linted.
- A human PR title's subject must start with an issue reference (`#N`). The
  `no-issue-required` label waives only that rule. Dependabot adds the label
  to its own PRs.
- The workflow runs on `pull_request`, not `pull_request_target`.

## Why

Under squash merging, the PR title becomes the commit on `main`. Linting the
title lints history without punishing work-in-progress commits on a branch.

With GitHub's default, a PR that has one commit uses that commit's message
instead, and nothing lints it. In `devcontainer-features`, release-please
builds versions and changelogs from those subjects, so a bad one can cause a
wrong or missing release.

## Rejected alternatives

- **Lint every commit:** punishes normal mid-review history.
- **Merge commits or rebase merging:** no single canonical message to lint.
- **Set the squash title by hand:** nothing reports a wrong value.
  infra-terraform's was documented as the PR title but was
  `COMMIT_OR_PR_TITLE` on Dec 29, 2026.
- **`pull_request_target`:** GitHub blocks it by default on public repos, so
  the required check never completed. An Actions policy allowing it can't be
  managed in Terraform.

## Tripwires

- The squash title is a default. The person who merges can still edit it in
  the merge dialog.
- Under `pull_request`, a PR can edit `conventional-commits.yml` and change
  its own check. The `main` ruleset still gates the merge.
- Dependabot and fork PRs get a read-only token, so the sticky comment on a
  bad title can't be posted for them. The job log still shows the reason.
- Dependabot titles depend on `commit-message.prefix` in
  `.github/dependabot.yml`.
