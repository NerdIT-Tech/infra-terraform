---
name: create-worktree
description: >-
  Creates a git worktree under .claude/worktrees/ on a new branch cut from the fresh default branch,
  or on an existing branch. Reuses an existing worktree instead of recreating it. Use when the user
  asks to "create a worktree", "make a worktree for issue N", or "start a worktree for X".
---

# create-worktree: a separate checkout for one branch

A worktree is a second working directory on its own branch, so work there
doesn't disturb the main checkout. Worktrees in this repo live under
`.claude/worktrees/`, which is gitignored.

## Inputs

- Working: the argument, which is one of a worktree name, a branch name, an
  issue reference, or a work description.
- Reference: [`../branch/SKILL.md`](../branch/SKILL.md), steps 2 to 4, for
  naming; [`../_shared/git-safety.md`](../_shared/git-safety.md).
- Tool: [`../_tools/default-branch.sh`](../_tools/default-branch.sh).

## Process

1. Run `base=$(sh .claude/skills/_tools/default-branch.sh)` and
   `git fetch origin --prune`.
2. Name the branch the way the `branch` skill does. Name the worktree with
   the branch's description part, for example `concurrency-groups`. The
   path is `.claude/worktrees/<name>`.
3. Check `git worktree list --porcelain`. If the path or the branch is
   already checked out in a worktree, report that worktree and stop.
4. Create the worktree:
   - Existing branch, local or on `origin`:
     `git worktree add .claude/worktrees/<name> <branch>`
   - New branch:
     `git worktree add -b <branch> .claude/worktrees/<name> origin/<base>`

   Inside Claude Code, the `EnterWorktree` tool with `path` switches the
   session into the new worktree.

## Output

The worktree path, its branch, and the base commit.

## Check

`git -C .claude/worktrees/<name> branch --show-current` prints the branch,
and `git -C .claude/worktrees/<name> status` is clean.
