---
name: branch
description: >-
  Creates a Git branch from the fresh default branch, with a short kebab-case name derived from an
  explicit name, an issue reference (#123 or URL), or a work description. Reuses an existing branch
  instead of recreating it. Use when the user asks to "create a branch", "start a branch for X", or
  "get a branch for issue N"; commit-push-pr also runs it.
---

# branch: cut a named branch from the fresh default branch

The repo is trunk-first: short-lived branches are cut from `main` and merged
by PR.

## Inputs

- Working: the argument, which is one of an explicit branch name, an issue
  reference, or a work description. A caller may also pass the base branch.
- Reference: [`../_shared/git-safety.md`](../_shared/git-safety.md).
- Tool: [`../_tools/default-branch.sh`](../_tools/default-branch.sh).

## Process

1. Resolve the base: the caller's base, or else
   `sh .claude/skills/_tools/default-branch.sh`. Then run
   `git fetch origin --prune`, unless the caller fetched already.
2. For an issue reference, run `gh issue view <n> --json number,title,labels`
   to get its title.
3. Derive the name, or take the explicit one as given:
   - Prefix with a type from [`../_shared/pr-title.md`](../_shared/pr-title.md)
     when the request or issue supports one: `fix/`, `feat/`, `docs/`,
     `chore/`. When the type isn't clear, omit the prefix.
   - Add the issue number when there is one, then a short lowercase
     kebab-case description. For example: `fix/137-concurrency-groups` or
     `feat/add-omada-repo`.
4. Validate it: it must not equal the default branch or a tag, and it must
   pass `git check-ref-format --branch <name>`. Refuse an invalid explicit
   name and say why. Don't rename it silently.
5. Reuse an existing branch: if `git branch --list <name>` or
   `git ls-remote --heads origin <name>` finds it, run `git switch <name>`,
   report the reuse, and stop.
6. Create it: `git switch -c <name> origin/<base>`. Uncommitted changes come
   along. That's the intent when the user asked for a branch for this work.
   If the request was only to create a branch and the tree is dirty, ask
   first.

## Output

The branch name, the base and its commit (for example, `origin/main` at
`69de078`), and whether uncommitted changes came along.

## Check

`git branch --show-current` prints the new name. `git status` shows the
tree you expected. This skill doesn't commit, push, or open a PR.
