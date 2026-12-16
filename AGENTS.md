# infra-terraform: agent entry

Terraform for the NerdIT-Tech GitHub organization: repositories, teams,
rulesets, and the AWS roles and state that the plan/apply pipeline uses.
This file routes. It holds no rules or procedures; follow the links.

## Where things live

| Path | What it holds |
| --- | --- |
| [`README.md`](README.md) | How the repo works and how to run it, including adding a repository |
| [`docs/adr/README.md`](docs/adr/README.md) | Decision records, and when to write one |
| `*.tf` (root) | Org, repositories, teams, imports, and the trust root |
| `modules/` | `github-repository` and `aws/tf-iams` |
| `.github/workflows/` | CI: plan, apply, drift, PR title lint, and guards |
| [`.claude/skills/CONTEXT.md`](.claude/skills/CONTEXT.md) | The skill catalog: every skill, the ship pipeline, shared rules |
| `.claude/agents/` | Subagent definitions |

## Where to go for a task

| Task | Go to |
| --- | --- |
| Add a GitHub repository to Terraform | skill `add-repository` |
| Ship working-tree changes as a PR | skill `commit-push-pr` |
| Commit only | skill `commit` |
| Start a branch, or a worktree | skill `branch`, or `create-worktree` |
| Bring a branch up to date with its base | skill `sync-branch` |
| Find whether an open issue tracks some work | skill `check-related-issue` |
| Record a design decision | [`docs/adr/README.md`](docs/adr/README.md) |
| Write any prose: replies, comments, commits, PRs, docs | skill `google-tech-writing` |
