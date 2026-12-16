---
name: sync-branch
description: >-
  Brings a branch (default: current) up to date with the branch it was cut from. Resolves the base
  from the user, the branch's open PR, or the default branch; fast-forwards a stale local base; then
  updates the branch by fast-forward when it's strictly behind, or by merge when it has diverged.
  Rebases only an unpushed branch, and only on request. Use when the user asks to "sync X with its
  base", "update this branch with main", or "is my branch behind".
---

# sync-branch: bring a branch up to date with its base

`git pull` knows a branch's upstream, not the branch it was cut from. This
skill finds the base, makes the local copy of the base current, and moves
the branch onto it in the least disruptive way.

## Inputs

- Working: the branch to sync (the current branch when none is given) and
  an optional base the user names.
- Reference: [`../_shared/git-safety.md`](../_shared/git-safety.md).
- Tool: [`../_tools/default-branch.sh`](../_tools/default-branch.sh).

## Process

1. **Preflight.** If `git branch --show-current` is empty (detached HEAD),
   ask which branch to sync. If the branch is the default branch, stop: it
   syncs from its own remote, with `git pull --ff-only`.
2. **Find the base**, taking the first answer from this list:
   1. The base the user named.
   2. The open PR's base: `gh pr view <branch> --json baseRefName --jq .baseRefName`.
   3. `sh .claude/skills/_tools/default-branch.sh`.

   If `git merge-base <branch> origin/<base>` isn't on the base's history
   where you'd expect, the branch was likely cut from another branch. Ask
   rather than guess.
3. **Fetch** with `git fetch origin --prune`. Use `origin/<base>` as the
   source. Use the local `<base>` instead only when it's ahead of
   `origin/<base>`, meaning it has unpushed commits the branch was cut from.
4. **Guard the tree.** A dirty tree stops the run. If the branch isn't
   checked out, run `git switch <branch>` and say so.
5. **Update.** Count with
   `git rev-list --left-right --count <branch>...<src>` (ahead, then
   behind):

   | State | Action |
   | --- | --- |
   | Equal, or ahead only | Nothing to do; report it |
   | Behind only | `git merge --ff-only <src>` |
   | Diverged | `git merge --no-edit <src>` |
   | Diverged, never pushed, and the user asks for a rebase | `git rebase <src>` |

   Never rebase a branch that exists on `origin`. On a conflict, stop and
   report it with the abort command.

## Output

The base and how you found it, the update type applied, and the branch's
final relation to the base.

## Check

`git merge-base --is-ancestor <src> <branch>` succeeds and `git status` is
clean. If you switched branches, say which branch is checked out now. This
skill doesn't push.
