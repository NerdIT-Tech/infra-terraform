# What the switch to OpenTofu touches

Research for [#289](https://github.com/NerdIT-Tech/infra-terraform/issues/289),
on the map [#287](https://github.com/NerdIT-Tech/infra-terraform/issues/287).
The decision to switch is already made
([#243](https://github.com/NerdIT-Tech/infra-terraform/issues/243)). This page
lists only facts: what in this repo changes, and what OpenTofu does
differently.

Read against `infra-terraform` at `b929829` and `NerdIT-Tech/.github` at
`8748a9c`, on 2026-12-28.

## Answer

OpenTofu supports every Terraform feature this repo uses. Nothing the repo
relies on is missing. The switch is a tooling change, not a language change:
no `.tf` file or test file needs a code change.

- **Pin OpenTofu 1.13.13.** It's the latest stable release (2026-12-22) and
  includes a security fix. It satisfies the existing `required_version =
  "~> 1.10"`.
- **All 82 module tests pass unchanged** under `tofu test`, and the root
  configuration passes `tofu validate` and `tofu fmt -check`. See
  [Verification](#verification).
- **The real work is in CI:** the eight shared composite actions in
  `NerdIT-Tech/.github` install Terraform with `hashicorp/setup-terraform` and
  call the `terraform` binary. Four `run:` steps in this repo call `terraform`
  directly.
- **The three lock files get rewritten.** Provider addresses move from
  `registry.terraform.io` to `registry.opentofu.org`, and every hash changes.
- **Cutover needs one fresh plan.** A plan file made by Terraform can't be
  applied by OpenTofu, so a PR planned before the switch must plan again.

## Verification

OpenTofu 1.13.13 (`linux_amd64`, checked against the release's
`SHA256SUMS`) ran on a copy of the repo, with no credentials and no backend:

| Command | Directory | Result |
| --- | --- | --- |
| `tofu init` then `tofu test` | `modules/github-repository` | 37 passed, 0 failed |
| `tofu init` then `tofu test` | `modules/aws/tf-iams` | 25 passed, 0 failed |
| `tofu init` then `tofu test` | `modules/aws/read-only-access` | 20 passed, 0 failed |
| `tofu init -backend=false`, `tofu validate` | root | Valid |
| `tofu fmt -check -recursive` | root | No changes |

`tofu init` printed this for each lock file that had a `hashicorp/aws` entry:

```text
OpenTofu automatically rewrote some entries in your dependency lock file:
  - registry.terraform.io/hashicorp/aws => registry.opentofu.org/hashicorp/aws
The version selections were preserved, but the hashes were not because the
OpenTofu project's provider releases are not byte-for-byte identical.
```

Nobody ran `tofu plan` against real state; that needs credentials.

## Findings by area

### Version pin

- **What the repo has:** `.terraform-version` holds `1.10.5`. Every
  `versions.tf` (root and the three modules) says `required_version =
  "~> 1.10"`, with a comment that ties `>= 1.10` to `use_lockfile`.
- **OpenTofu:** the current release lines are 1.13.x (latest 1.13.13) and
  1.12.x (latest 1.12.15), both released on 2026-12-22. The 1.13.13 release
  resolves GHSA-3mc8-9hxh-qf8w.
  ([releases](https://github.com/opentofu/opentofu/releases/tag/v1.13.13))
- **Match:** OpenTofu checks `required_version` against its own version, so
  1.13.13 satisfies `~> 1.10`. Every feature the repo uses arrived in
  OpenTofu 1.10.0 or earlier (see the rows below), so 1.10 is the floor.
- **Optional:** OpenTofu 1.12 adds a `language` block that states OpenTofu
  constraints apart from other tools. The 1.12 changelog advises module
  authors to wait until they require 1.12 or later.
  ([v1.12 CHANGELOG](https://github.com/opentofu/opentofu/blob/v1.12/CHANGELOG.md))
- **Upgrade notes since 1.10** that touch this repo: in 1.11, generated mock
  values follow the provider schema more closely, so an invalid mock can start
  failing. The repo's mocks pass on 1.13.13. The rest (WinRM removal,
  `azurerm` backend arguments, macOS floors, `base64gzip` output) don't apply.
  ([v1.11](https://github.com/opentofu/opentofu/blob/v1.11/CHANGELOG.md),
  [v1.13](https://github.com/opentofu/opentofu/blob/v1.13/CHANGELOG.md))

### Test framework and mocks

- **What the repo has:** five `*.tftest.hcl` files. They use `run` blocks with
  `command = plan` and `command = apply`, `expect_failures`, file-level and
  run-level `variables`, real `provider "aws"` blocks with fake credentials and
  skip flags, `mock_provider "github" {}`, and `mock_provider "aws"` with a
  `mock_data` default.
- **OpenTofu:** `tofu test` runs `*.tftest.hcl` files and documents all of
  these blocks. If a `.tofutest.hcl` file has the same base name as a
  `.tftest.hcl` file, OpenTofu runs the `.tofutest.hcl` file and ignores the
  other. ([`tofu test`](https://opentofu.org/docs/cli/commands/test/))
  `mock_provider`, `mock_resource`, and `mock_data` arrived in 1.8.0, as did
  `override_resource`, `override_data`, and `override_module`.
  ([v1.8 CHANGELOG](https://github.com/opentofu/opentofu/blob/v1.8/CHANGELOG.md))
- **Change needed:** none to the files. Comments and docs that say
  `terraform -chdir=modules/github-repository test` (the test file header,
  ADR-0005) need the new command name.
- **Existing gap, not caused by the switch:** no workflow runs the module
  tests. `terraform-lint-scan` runs `fmt`, `init -backend=false`, `validate`,
  TFLint, and Trivy, and nothing else.

### S3 backend and its lock file

- **What the repo has:** `backend "s3" {}`, with bucket, key, region, and
  `use_lockfile=true` passed as `-backend-config` flags by
  `terraform-init-s3`. `terraform-release-lock` deletes
  `s3://<bucket>/<key>.tflock` after a run.
- **OpenTofu:** native S3 locking without DynamoDB arrived in 1.10.0
  ([v1.10 CHANGELOG](https://github.com/opentofu/opentofu/blob/v1.10/CHANGELOG.md)).
  You turn it on with `use_lockfile=true`; it uses conditional writes with the
  `If-None-Match` header
  ([S3 backend](https://opentofu.org/docs/language/settings/backends/s3/)).
  The lock object name is the state key plus `.tflock`, the same as Terraform
  (`lockFileSuffix = ".tflock"` in
  [`internal/backend/remote-state/s3/client.go`](https://github.com/opentofu/opentofu/blob/v1.13.13/internal/backend/remote-state/s3/client.go)).
- **Change needed:** none to the backend, the bucket, or
  `terraform-release-lock`'s object path. The plan lock (ADR-0010) uses its
  own objects and doesn't call either tool.

### `import`, `moved`, and `removed` blocks

- **What the repo has:** `imports.tf` holds two `import` blocks with `to` and
  `id` (pending adoption of two Pages sites, #267). `repositories.tf` tells
  maintainers to add a `moved` block when they rename a key. No `removed`
  block exists today.
- **OpenTofu:** supports `import` blocks with `to` and `id`
  ([import](https://opentofu.org/docs/language/import/)). `removed` blocks and
  `for_each` in `import` blocks arrived in 1.7.0
  ([v1.7 CHANGELOG](https://github.com/opentofu/opentofu/blob/v1.7/CHANGELOG.md)).
  `moved` blocks come from the shared code base. In 1.12, `import` also takes
  an `identity` argument, and `lifecycle` gains `destroy = false`.
- **Change needed:** none. `tofu validate` accepts `imports.tf` as is.

### Lock files and registry addresses

- **What the repo has:** three lock files: the root, `modules/aws/tf-iams`, and
  `modules/github-repository`. All use `registry.terraform.io/...` addresses.
  Each provider has one `h1:` hash and a set of `zh:` hashes.
- **OpenTofu:** an unqualified source such as `hashicorp/aws` resolves to
  `registry.opentofu.org`
  ([provider requirements](https://opentofu.org/docs/language/providers/requirements/)).
  Both providers the repo uses exist there, at the locked versions.
- **How `tofu init` rewrites a Terraform lock file**
  ([`internal/depsfile/locks.go`](https://github.com/opentofu/opentofu/blob/v1.13.13/internal/depsfile/locks.go)):
  - Entries in `registry.terraform.io/hashicorp/*` get a new
    `registry.opentofu.org` entry with the same version and constraints and
    no hashes. That's `hashicorp/aws`.
  - Entries in any other namespace aren't carried over. `integrations/github`
    is in this group: `tofu init` resolves `~> 6.0` again, as if no lock
    existed. Today that picks 6.13.0, the same version as the lock, but on a
    later day it can pick a newer 6.x.
  - The old `registry.terraform.io` entries drop out, and fresh hashes come
    from the OpenTofu registry. Since 1.12, `tofu init` records hashes for
    every platform the registry reports. The rewritten root lock file has 28
    `h1:` hashes against two today.
    ([v1.12 CHANGELOG](https://github.com/opentofu/opentofu/blob/v1.12/CHANGELOG.md))
- **State:** when OpenTofu loads state, it rewrites in memory any provider
  address on `registry.terraform.io` to `registry.opentofu.org`. This applies
  in every namespace, unless the configuration names `registry.terraform.io`
  in full. `OPENTOFU_STATEFILE_PROVIDER_ADDRESS_TRANSLATION=0` turns this
  off. The repo's sources are unqualified, so the translation applies.
  ([`internal/tofumigrate/tofumigrate.go`](https://github.com/opentofu/opentofu/blob/v1.13.13/internal/tofumigrate/tofumigrate.go))
- **Change needed:** commit the three rewritten lock files in the switch PR.
  Check that `integrations/github` still resolves to the intended version.

### Plan files

- **What the repo has:** `terraform-pr.yml` uploads a `tfplan` artifact.
  `terraform-apply.yml` downloads it and applies it after merge (ADR-0002).
- **OpenTofu:** a plan file records the version that created it. OpenTofu
  refuses a plan file from any other version of OpenTofu or Terraform: "plan
  files cannot be transferred between different versions of OpenTofu /
  Terraform."
  ([`internal/plans/planfile/tfplan.go`](https://github.com/opentofu/opentofu/blob/v1.13.13/internal/plans/planfile/tfplan.go))
- **Change needed:** none to the workflows. At cutover, any open PR with a
  Terraform-made `tfplan` must plan again before its merge applies. The same
  rule already holds for every version bump.

### State encryption

- **What the repo has:** none. The bucket uses S3 server-side encryption
  (`trust-root.tf`).
- **OpenTofu:** client-side state and plan encryption arrived in 1.7.0
  ([v1.7 CHANGELOG](https://github.com/opentofu/opentofu/blob/v1.7/CHANGELOG.md)).
  It's opt-in.
- **Change needed:** none. The switch doesn't require it. Turning it on is a
  separate decision; Terraform can't read encrypted state, so it removes the
  way back.

### Composite actions in `NerdIT-Tech/.github`

These actions run Terraform for this repo. A code search of the org finds no
other repo that calls them today.

| Action | Terraform-specific parts |
| --- | --- |
| `terraform-fmt` | `hashicorp/setup-terraform` v4.0.1 (`terraform_version`), `terraform fmt -check -diff`, error text "Run `terraform fmt`" |
| `terraform-init` | `hashicorp/setup-terraform`, `terraform init` |
| `terraform-init-s3` | calls `terraform-init`; input `terraform-version` |
| `terraform-validate` | `hashicorp/setup-terraform`, `terraform validate -json` |
| `terraform-plan` | `terraform plan`; reads `steps.plan.outputs.stdout` from the setup-terraform wrapper |
| `terraform-lint-scan` | calls `terraform-fmt`, `terraform-init`, `terraform-validate`, and `tflint`; input `terraform-version` |
| `tflint` | `terraform-linters/setup-tflint`; no Terraform binary |
| `terraform-release-lock` | `aws s3 rm` of `<key>.tflock`; no Terraform binary |

The `terraform-plan-lock-*` actions only read and write S3 objects. They don't
change.

- **Setup action:** `opentofu/setup-opentofu` v2.0.2 (commit
  `a1320f892987e89d278cc92dc5adc984fb93aca4`, 2026-06-29). Its inputs differ
  from `setup-terraform`: `tofu_version`, `tofu_version_file`, and
  `tofu_wrapper`. Its wrapper exposes the same `stdout`, `stderr`, and
  `exitcode` outputs, so `terraform-plan`'s PR comment keeps working after the
  rename. `tofu_version` defaults to `latest`, so callers must pass a version.
  By default the action checks the binary against the release's
  `SHA256SUMS`.
  ([action.yml](https://github.com/opentofu/setup-opentofu/blob/v2.0.2/action.yml))
- **Change needed:** in `NerdIT-Tech/.github`, swap the setup action and the
  binary name in five actions, and decide whether the actions and their
  `terraform-version` inputs get new names. These are release-please packages,
  so a rename or an input change is a new major tag, and this repo's `uses:`
  lines follow.

### Call sites in this repo

- **`.github/actions/terraform-job/action.yml`:** reads `.terraform-version`
  and passes it to `terraform-init-s3`. Its error text and its
  `terraform-version` output carry the name.
- **`run:` steps that call `terraform`:**
  - `terraform-drift.yml`: `terraform plan -detailed-exitcode`.
  - `terraform-pr.yml`: `terraform show -json` into `check-no-destroy.py`.
  - `terraform-apply.yml`: `terraform show -json` into `check-no-destroy.py`,
    and `terraform apply`.
- **Environment variables:** `TF_IN_AUTOMATION`, `TF_VAR_*`, and
  `TF_PLUGIN_CACHE_DIR` keep their names in OpenTofu
  ([environment variables](https://github.com/opentofu/opentofu/blob/v1.13.13/website/docs/cli/config/environment-variables.mdx)).
- **Scripts:** `check-no-destroy.py` reads only `resource_changes[].change.actions`
  from the JSON plan, which OpenTofu emits in the same shape. The other
  scripts parse `.tf` files and workflow YAML, not tool output.
- **Path filters:** `terraform-changed-filter.yml`, `terraform-apply.yml`'s
  `on.push.paths`, and `check-terraform-paths.py` list `**.tf`,
  `.terraform.lock.hcl`, and `.terraform-version`. They need a change only if
  the repo renames `.terraform-version` or adds `.tofu` files.
- **Names only:** workflow and job names, the `terraform-plan` comment header,
  the `terraform` commit scope, and the `terraform_iac` profile. The switch
  works without renaming any of them.

### TFLint and Trivy

- **TFLint:** documents compatibility with Terraform only (up to Terraform
  v1.17), with its own parser. It says nothing about OpenTofu.
  ([compatibility](https://github.com/terraform-linters/tflint/blob/master/docs/user-guide/compatibility.md))
  The repo uses no OpenTofu-only syntax, so the linter keeps parsing it; this
  run didn't execute TFLint to confirm. If the repo later adopts
  OpenTofu-only syntax, such as the `language` block, TFLint might reject it.
- **Trivy:** scans the `.tf` files as configuration and doesn't call the
  binary. No change.

### Devcontainer

- **What the repo has:** `ghcr.io/devcontainers/features/terraform:1`
  (resolved 1.5.1 in `devcontainer-lock.json`) with no version option.
- **OpenTofu:** `ghcr.io/devcontainers-extra/features/opentofu` (version
  1.0.0) installs from GitHub releases. Its `version` option defaults to
  `latest`, so the repo should set it to the pinned version.
  ([devcontainer-feature.json](https://github.com/devcontainers-extra/features/blob/main/src/opentofu/devcontainer-feature.json))
- **Change needed:** swap the feature, set `version`, and regenerate
  `devcontainer-lock.json`. The feature also adds the
  `opentofu.vscode-opentofu` extension. `.vscode/settings.json` holds only
  spelling words and needs no change.

### Dependabot

- **What the repo has:** `package-ecosystem: "terraform"` at `/`.
- **Dependabot:** supports an `opentofu` ecosystem for version updates, not
  security updates. It updates modules and providers in `.tf` and `.tofu`
  files, and it updates `.terraform.lock.hcl` when present.
  ([supported ecosystems](https://docs.github.com/en/code-security/dependabot/ecosystems-supported-by-dependabot/supported-ecosystems-and-repositories))
- **Change needed:** change the ecosystem to `opentofu`. Neither ecosystem
  updates `.terraform-version`, so the OpenTofu pin stays a manual bump, as
  the Terraform pin is today.

### Docs

`README.md` (state section, the `use_lockfile` and Terraform `>= 1.10` note),
ADR-0003 (`use_lockfile`, "Terraform >= 1.10"), ADR-0005 (the test command),
ADR-0007, and `GLOSSARY.md` name Terraform as the tool. They need edits, and
the switch itself warrants an ADR, as the map's notes ask.

## What OpenTofu lacks or does differently

Nothing the repo relies on is missing. These differences matter:

1. **`integrations/github` loses its lock pin at the first `tofu init`.**
   Only `hashicorp/*` entries keep their version.
2. **Every lock file hash changes,** and the files grow to cover all
   platforms.
3. **Plan files don't cross tools,** so the first post-switch merge needs a
   fresh plan.
4. **TFLint doesn't claim OpenTofu support.** It works on today's syntax.
5. **Dependabot's `opentofu` ecosystem has no security updates,** the same as
   the `terraform` ecosystem.

## Open questions

- **Names in `NerdIT-Tech/.github`:** keep the `terraform-*` action names and
  `terraform-version` inputs, or publish `tofu-*` actions as new majors? It
  decides how many `uses:` lines and tags change.
- **`.terraform-version`:** keep the file name, or rename it to
  `.opentofu-version`? A rename touches the path filters and their guard.
- **Module tests in CI:** the switch PR is a natural place to add a
  `tofu test` step, since no workflow runs the 82 tests today.
- **Rollback window:** after the first `tofu apply`, the state records
  `registry.opentofu.org` provider addresses. This research didn't check how
  Terraform reads that state back. If the plan needs a way back, test it
  first.
