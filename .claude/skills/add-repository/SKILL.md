---
name: add-repository
description: >-
  Adds a GitHub repository to Terraform: an entry in the repository list in repositories.tf using a
  profile and only the policy overrides it needs, and an import when the repository already exists.
  Checks with fmt, validate, and tflint, then hands off to commit-push-pr. Use when the user asks to "add a repository", "manage repo X with Terraform", or
  "create a new repo in infra-terraform".
---

# add-repository: define a new repository in Terraform

The procedure lives in the README. This skill names the inputs, the
decisions to make, and the check. If the README and this file disagree, the
README wins; fix this file.

## Inputs

- Working: the repository's name, description, visibility, and topics, and
  whether it already exists on GitHub. Ask for anything you can't infer.
- Reference, read in this order:
  1. [`README.md`](../../../README.md), section "Adding a repository": the
     procedure.
  2. [`modules/github-repository/variables.tf`](../../../modules/github-repository/variables.tf):
     `profile`, the `policy` override object, and every other argument.
  3. [`repositories.tf`](../../../repositories.tf): existing entries in
     `local.repositories` to copy the style from.
  4. [`imports.tf`](../../../imports.tf): only when the repository already
     exists.

## Process

1. Pick the `profile`: `standard` (the default) for a new repository,
   `adopted_legacy` for an existing one adopted as it is, or `terraform_iac`
   for a repository gated by its own plan pipeline. Set in `policy` only
   what differs from the profile.
2. Add an entry to `local.repositories` in `repositories.tf`, keyed by the
   repository name (`"servicenow-sdk-for-go"`). Use topics, not name
   prefixes, to group repositories. The engineering team's access in
   `teams.tf` follows the list, so don't edit `teams.tf`. Elsewhere, refer to
   the repository as `module.repository["<name>"].name`, never as a string.
3. If the repository already exists, add an import block to `imports.tf`
   and follow the rules in that file's header comment. Without it, the plan
   tries to create a repository that's already there:
   ```hcl
   import {
     to = module.repository["<repository-name>"].github_repository.this
     id = "<repository-name>"
   }
   ```
   Once the apply lands and a later plan is clean, delete the block.
4. Hand off to `commit-push-pr`. A typical title is
   `feat(github): #<n> add the <name> repository`.

## Output

The changed `repositories.tf` and, for an existing repository, `imports.tf`.

## Check

From the repo root, these must pass. CI runs the same three before the plan.

```bash
terraform fmt -check -recursive
terraform init -backend=false -input=false >/dev/null && terraform validate
tflint
```

The `Plan` check on the PR is the final check. It must show the repository
being created, or imported, and nothing destroyed.
