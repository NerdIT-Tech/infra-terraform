# Skills: catalog and ship pipeline

Each folder here is one skill and does one job. Its `SKILL.md` is its
contract: Inputs, Process, Output, and Check. Rules that more than one skill
needs live once in `_shared/`. Steps that are code live in `_tools/`, and
every skill runs them from the repo root.

## Skills

| Skill | Job | Output |
| --- | --- | --- |
| [`commit-push-pr`](commit-push-pr/SKILL.md) | Ship the working tree as a PR; runs the pipeline below | PR URL |
| [`check-related-issue`](check-related-issue/SKILL.md) | Find an open issue that tracks the work | One verdict line |
| [`branch`](branch/SKILL.md) | Cut a named branch from the fresh default branch | Branch name |
| [`commit`](commit/SKILL.md) | Turn staged work into atomic, well-formed commits | Commit SHAs |
| [`sync-branch`](sync-branch/SKILL.md) | Bring a branch up to date with its base | Update type applied |
| [`create-worktree`](create-worktree/SKILL.md) | Create a worktree on a new or existing branch | Worktree path |
| [`add-repository`](add-repository/SKILL.md) | Add a repository module to `repositories.tf` | Validated `.tf` change |
| [`google-tech-writing`](google-tech-writing/SKILL.md) | Style rules for all prose; reference, not a step | None |

## The ship pipeline

`commit-push-pr` runs these in order. Each step's output is the next
step's input, and each step stops the run on a failed check.

1. `check-related-issue` → `RELATED_ISSUE=<n>`, `CANDIDATES=…`, or `NO_RELATED_ISSUE`
2. `branch` → a branch cut from `origin/<default>`
3. `commit` → commits whose body closes the issue, if any
4. Push, then open the PR with a title that follows `_shared/pr-title.md`

## Shared factory

- [`_shared/git-safety.md`](_shared/git-safety.md): what no skill does to
  history, stashes, or a dirty tree.
- [`_shared/pr-title.md`](_shared/pr-title.md): commit and PR title format,
  and where the lint rules come from.
- [`_tools/default-branch.sh`](_tools/default-branch.sh): prints the default
  branch name. Every skill that needs the trunk runs this.
- [`_tools/issue-score.py`](_tools/issue-score.py): scores open issues
  against a work description and prints the verdict.

## Deliberate breaks from the ICM defaults

- **No numbered folders.** A skill's folder name is its slash command, so
  the pipeline order lives in the list above and in `commit-push-pr`.
- **`SKILL.md`, not `CONTEXT.md`, is each step's contract.** Claude Code
  only loads a skill from a file named `SKILL.md`.
- **No `check.md` files.** A skill's product is git state: a branch, a
  commit, or a PR. Status lives there, and each Check section names the
  command that reads it.
- **`_shared/` and `_tools/` have no `SKILL.md`,** so Claude Code doesn't
  load them as skills.
