# ADR-0013: OpenTofu runs this configuration

**Status:** Accepted

## Decision

- OpenTofu plans and applies this configuration, in CI and by hand. CI
  installs the version in `.opentofu-version`.
- "Terraform" stays the name for the configuration, the workflows, the GitHub
  App, and the commit scope. "OpenTofu" and `tofu` name only the CLI.
- The root `language` block in `versions.tf` makes Terraform stop with
  "Unsupported block type". Keep it, and don't add other OpenTofu-only syntax
  without weighing the way back.
- State encryption stays off (ADR-0003).

## Why

The homelab already uses OpenTofu, so one CLI covers both. OpenTofu also has
an open source license, and features Terraform lacks, such as `lock_tags`.

## Rejected alternatives

- **Stay on Terraform:** two CLIs to keep current.
- **Rename everything to OpenTofu:** job names are required checks, role trust
  names the workflow files, and the App name is an identity. Renaming them is
  risk with no gain.
- **Run both CLIs for a while:** the first OpenTofu apply rewrites state, so
  Terraform can fail to load it.

## Tripwires

- Lock files and state hold `registry.opentofu.org` provider addresses. Don't
  regenerate a lock file with `terraform init`.
- Without the `language` block, `terraform init` succeeds, so an admin applying
  `trust-root.tf` by hand could use the wrong CLI.

### The way back to Terraform

This was tested on local state with other providers, not on this repo's state.
It works only while state encryption is off.

1. Revert the switch on a branch, and remove any OpenTofu-only syntax.
2. With that branch checked out and admin credentials, run `terraform init`
   against the S3 backend, then these commands. Ignore an `init` error about
   providers from `registry.opentofu.org`.

   ```sh
   terraform state replace-provider registry.opentofu.org/hashicorp/aws registry.terraform.io/hashicorp/aws
   terraform state replace-provider registry.opentofu.org/integrations/github registry.terraform.io/integrations/github
   ```

3. Run `terraform init` again, confirm that the plan is empty, and merge the
   revert.
