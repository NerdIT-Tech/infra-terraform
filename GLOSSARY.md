# Glossary

**Terraform**
The configuration language, and the name for what this repo builds with it: the configuration, the workflows, the GitHub App, and the commit scope. It doesn't name the tool that runs the configuration.

**OpenTofu**
The command-line tool that plans and applies the Terraform configuration. Its command is `tofu`.

**Plan lock**
The single claim that lets one Terraform-changing PR have a live plan at a time. While it is held, every other Terraform-changing PR is blocked from planning.

**Holder PR**
The PR that currently owns the plan lock. It can re-plan freely while it holds the lock.

**Blocked PR**
A Terraform-changing PR that tried to plan while another PR held the plan lock. Its `Plan` check fails with a message naming the holder.

**Plan producer**
The workflow, defined on `main` rather than in the PR, that builds the saved plan a merge applies. A plan that any other workflow built is never applied.

**`/plan`**
A PR comment, from someone with write access, that takes the plan lock for that PR and re-runs its plan. Refused with a reply if another PR holds the lock.

**`/unlock`**
A PR comment, from someone with write access, that force-releases the plan lock whoever holds it. For abandoned or wedged locks.

**Operator user**
The IAM user a human signs in to the AWS console with instead of root. Its only permission is assuming the read-only role, with MFA. Terraform never holds its password, access keys, or MFA device.

**Read-only role**
The IAM role, `read-only` by default, that the operator user switches to. It trusts only the operator user, with MFA, and carries only the AWS managed `ReadOnlyAccess` policy.

**Repository list**
`local.repositories` in `repositories.tf`: one entry per managed GitHub repository, keyed by repository name. One `module "repository"` call creates each entry's repository, and the team grants and the `ci_role_arns` output read the same list.

**Protected resource**
A resource whose delete, replacement, or removal from Terraform's management needs deliberate approval. Every resource is protected unless its type is replaceable.

**Replaceable resource**
A resource that Terraform can recreate fully from its configuration, and whose brief absence removes no protection.
