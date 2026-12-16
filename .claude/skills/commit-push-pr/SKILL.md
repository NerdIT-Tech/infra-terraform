---
name: commit-push-pr
description: >-
  Ships the current working-tree changes as a GitHub PR against the default branch: checks for a
  related open issue, puts the work on a branch, commits it, pushes, and opens the PR with a
  lint-passing title and the repo's PR template. Links the issue, or labels the PR
  no-issue-required when none tracks the work. Use when the user asks to "commit, push, and open a
  PR", "ship these changes", or "commit and PR this". Never pushes to the default branch.
---

# commit-push-pr: ship the working tree as a PR

This skill is the ship pipeline. It runs other skills in order, and each
step stops the run when its check fails. The order is listed in
[`../CONTEXT.md`](../CONTEXT.md).

## Inputs

- Working: the uncommitted changes, the current branch, and an optional
  issue reference (`#123`, a URL, or a title).
- Reference: [`../_shared/pr-title.md`](../_shared/pr-title.md),
  [`../_shared/git-safety.md`](../_shared/git-safety.md), and
  [`.github/pull_request_template.md`](../../../.github/pull_request_template.md).
- Tool: [`../_tools/default-branch.sh`](../_tools/default-branch.sh).

## Process

1. **Preflight.** Run `gh auth status` and
   `base=$(sh .claude/skills/_tools/default-branch.sh)`. Stop if either fails.
2. **Something to ship.** If `git status --porcelain` is empty, stop and
   report that there's nothing to ship. If the branch has unpushed commits,
   offer to push them and open a PR, but don't do it unasked.
3. **Issue.** Use the issue the user gave. Otherwise run
   `check-related-issue` with the request, the branch name, and a summary of
   the diff:
   - `RELATED_ISSUE=<n>` becomes the issue for the rest of the run.
   - `ALREADY_IN_PR=<m>`: stop. Name the PR that covers it.
   - `CANDIDATES=…`: stop and ask which issue applies, if any.
   - `NO_RELATED_ISSUE`: the PR gets the `no-issue-required` label.
4. **Branch.**
   - On the default branch or a detached HEAD, run `branch` with the issue
     or a work description as the seed. It fetches and cuts from
     `origin/<base>`, and your changes come along. If git refuses because
     your changes conflict with newer commits on `origin/<base>`, stop and
     report it.
   - On another branch, stay on it. If it's behind `origin/<base>`, say so
     and offer `sync-branch`; don't rebase it.
5. **Commit.** Run `commit`, passing the issue number so the body gets
   `Closes #<n>`.
6. **Push.** Run `git push -u origin <branch>`. If the push is rejected as
   non-fast-forward, stop and offer `sync-branch`. Never force.
7. **Open the PR.**
   - Title: from `pr-title.md`. With an issue it's
     `<type>(<scope>): #<n> <subject>`. Without one, drop `#<n>` and add
     `--label no-issue-required`.
   - Body: fill the What and Why sections of the PR template from the
     commits, and add `Closes #<n>` when there's an issue. Leave Plan output
     for the `Plan` check to supply, and leave the checklist unticked for
     the reviewer.
   - Run `gh pr create --base <base> --head <branch> --title … --body-file …`.

## Output

The PR URL, title, linked issue or label, and branch.

## Check

`gh pr view --json url,title,baseRefName,headRefName,labels` shows the right
base and head, and either the issue link or the `no-issue-required` label.
`git status` reports the branch is up to date with `origin/<branch>`. The
`Lint PR title` check on the PR passes. If it fails, fix the title with
`gh pr edit --title`.
