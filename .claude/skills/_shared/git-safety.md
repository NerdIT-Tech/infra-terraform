# Git safety rules for every skill

These rules hold in every skill unless the user explicitly says otherwise
for this one action. When a rule would block the task, stop and say which
rule and why.

- **Never force-push** (`--force`, `--force-with-lease`), and never push to
  the default branch.
- **Never rewrite pushed history.** No rebase, amend, or reset of a commit
  that exists on `origin`. A branch that has never been pushed can be
  rebased, but only when the user asks for it.
- **Anchor on `origin/<base>`,** never on a local base branch that may be
  stale. Run `git fetch origin --prune` first.
- **Reuse, never recreate.** An existing branch or worktree is checked out
  or reported, never deleted and made again.
- **A dirty working tree stops any skill that would move it** unless the
  task is to carry those changes. Never stash and continue on your own.
  The stash stack is shared with other worktrees and sessions.
- **Stop on conflicts.** Don't auto-resolve. Report the state and the
  abort command (`git merge --abort` or `git rebase --abort`).
- **Don't skip hooks** (`--no-verify`). If a hook rejects a commit, fix the
  cause and make a new commit.
- **Never fake a negative.** A failed `gh` or `git` call is an error to
  report, not an empty result.
