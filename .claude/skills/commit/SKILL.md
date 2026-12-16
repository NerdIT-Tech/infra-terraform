---
name: commit
description: >-
  Writes well-formed git commits: inspects the tree, stages only the intended files, splits work
  into atomic commits, and writes a <type>(<scope>) subject with a why-focused body. Never stages
  secrets, skips hooks, amends pushed commits, or pushes. Use when the user asks to "commit",
  "stage and commit", or "write a good commit message"; commit-push-pr also runs it.
---

# commit: turn working-tree changes into atomic commits

A commit is a unit of meaning, not a unit of time. Branch commits aren't
linted here, because the PR title becomes the commit on `main`. Clear
commits still make review, revert, and `git bisect` work.

## Inputs

- Working: `git status`, `git diff`, `git diff --cached`, and
  `git log --oneline -10` for the house style. An issue number, if the
  caller has one.
- Reference: [`../_shared/pr-title.md`](../_shared/pr-title.md) for the
  subject shape, and [`../_shared/git-safety.md`](../_shared/git-safety.md).

## Process

1. Commit only when asked. Finishing the work isn't a request to commit.
2. Decide the grouping and say it: one commit or several, and what goes in
   each. Keep a change with its tests. Split independent changes, using
   `git add -p` when they share a file.
3. Stage explicit paths only, never `git add -A` or `git add .`. Before
   committing, read `git diff --cached` for secrets, `.tfvars`, state files,
   and build output.
4. Write the message:
   - Subject: `<type>(<scope>): <subject>`, from `pr-title.md`. Add
     `#<issue>` to the subject when there is an issue. Imperative,
     lowercase, under 72 characters, no closing period.
   - Body, when the diff doesn't explain itself: why the change was made,
     the trade-off, and what behavior changed. Wrap at 72. Use a
     `BREAKING CHANGE:` footer for a breaking change and `Closes #<n>` for
     an issue.
   - Trailers: add the co-author trailer that the user or the harness asks
     for. The repo has no fixed one.
5. Commit with a heredoc or `-F` file for multi-line messages. If a hook
   rejects the commit, fix the cause and commit again; don't amend.

## Output

The hash and subject of each commit.

## Check

`git log --stat -<n>` shows only the intended files in each commit, and
`git status` no longer lists them. This skill doesn't push.
