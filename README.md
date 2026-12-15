# infra-terraform

Terraform for `NerdIT-Tech`'s GitHub-managed assets — repositories today,
teams/permissions/etc. as they're added later.

> **Why things are built this way:** this README covers *what* runs and
> *how* to set it up. For the reasoning behind a choice — what was
> considered and rejected, and what it obligates future changes to respect
> — see [`docs/adr/`](docs/adr/README.md).

## Structure

- `modules/github-repository/` — reusable module wrapping `github_repository`
  and (optionally) branch protection on its default branch. Every managed
  repo is one module call, not a copy-pasted resource block
  ([ADR-0009](docs/adr/0009-one-module-per-repo.md)).
- `modules/aws/tf-iams/` — reusable module wrapping one repo's plan/apply AWS
  IAM role pair: OIDC trust (branches, GitHub Actions environment, and/or
  specific workflow files) plus scoped Terraform state S3 access
  ([ADR-0020](docs/adr/0020-modularize-ci-roles.md)).
- `modules/github-app-installation/` — reusable module wrapping
  `github_app_installation_repositories`, the authoritative/declarative
  resource for which repos an already-installed GitHub App can access. It
  doesn't create the App itself — GitHub has no API for that outside the
  interactive manifest flow — see
  [Adding a managed App installation](#adding-a-managed-app-installation).
- `repositories.tf` — one `module` block per repository this org manages,
  including `infra-terraform` itself
  ([ADR-0023](docs/adr/0023-manage-infra-terraform-repo-via-normal-pipeline.md)).
- `github-app-installations.tf` — one `module` block per GitHub App
  installation whose repository access this org manages.
- CI role pairs — a repo's AWS plan/apply IAM roles come from the optional
  `ci` argument on its `modules/github-repository` call (see
  [Adding a Terraform-consuming repo](#adding-a-terraform-consuming-repo),
  [ADR-0019](docs/adr/0019-move-per-repo-ci-roles-out-of-bootstrap.md),
  [ADR-0020](docs/adr/0020-modularize-ci-roles.md), and
  [ADR-0042](docs/adr/0042-repo-module-owns-ci-identity.md)).
- `providers.tf`, `versions.tf`, `variables.tf`, `outputs.tf` — root wiring.
- `trust-root.tf` — this repo's own state backend (S3 bucket, GitHub OIDC
  provider) and `infra-terraform`'s *own* plan/apply role pair. It lives in
  the same config and state as everything else
  ([ADR-0026](docs/adr/0026-merge-bootstrap-into-main-state.md)), but CI can
  only *plan* it, never apply it — see
  [Changing the state backend](#changing-the-state-backend).

### Adding a repository

Copy the `module "servicenow_sdk_for_go"` block in `repositories.tf`, give it
a new module name and `name`, and adjust the other arguments. See
`modules/github-repository/variables.tf` for everything that's configurable
(visibility, topics, merge settings, branch protection, etc). Pick a
`profile` (`standard` when omitted, `adopted_legacy`, `terraform_iac`) and
state only what differs from it
([ADR-0029](docs/adr/0029-repo-module-owns-policy-via-profiles.md)).

If the repo also needs an App installation, reference it as
`module.<name>.name`, never as a string
([ADR-0030](docs/adr/0030-repo-identity-by-module-output.md)).

### Adding a managed App installation

GitHub Apps themselves can't be created via Terraform — the API only
supports the interactive manifest flow or the web UI, never a plain
declarative call. What Terraform *can* manage is which repos an
already-installed App has access to.

> **Not usable from CI today.** The underlying API only accepts a user token,
> not the App installation token CI uses, so applies fail with a 403. See the
> update in [ADR-0022](docs/adr/0022-github-app-installation-repo-access.md).

1. Create the App (same shape as [Authentication's one-time
   setup](#one-time-setup) below, but for the new App instead of this
   repo's own): **Settings → Developer settings → GitHub Apps → New GitHub
   App**, set the permissions it actually needs, then install it on
   `NerdIT-Tech`.
2. During install, choose **Only select repositories** — Terraform manages
   the selection from here, so it's fine to start with none/any subset.
3. Note the installation's ID from its URL
   (`github.com/organizations/NerdIT-Tech/settings/installations/<id>`).
4. Copy the commented-out example block in `github-app-installations.tf`,
   give it a module name, and set `installation_id` and the full list of
   `repositories` it should have access to, as `module.<repo>.name`
   references. This list is authoritative —
   any repo added to the installation outside Terraform is removed on the
   next apply.

### Adding a Terraform-consuming repo

Only relevant for a repo that runs its *own* Terraform against this org's
shared state bucket (today: `gitops`) — not every repo managed above needs
this. Set the module's `ci` argument in `repositories.tf` (see gitops's
block): `github_owner = var.github_owner`, `oidc_provider_arn`,
`state_bucket_arn` (as gitops does, from `trust-root.tf`), and a `config`
with its `state_keys` and, optionally
([ADR-0020](docs/adr/0020-modularize-ci-roles.md)); never set `repo_name`,
the module supplies it from its own name
([ADR-0042](docs/adr/0042-repo-module-owns-ci-identity.md)):

- `plan_environment`/`apply_environment` if that repo's jobs declare a
  GitHub Actions environment other than `"production"` — see
  [ADR-0018](docs/adr/0018-plan-role-trusts-optional-repo-environment-claim.md).
- `plan_refs` (default `["main"]`) — branches, beyond the always-trusted
  `pull_request` run, whose push-triggered plan job is trusted.
- `apply_refs` (default `[]`) — branches *additionally* trusted for apply
  via a ref-based claim, on top of the environment gate.
  **Read the module's `apply_refs` warning before setting this**: it lets
  a push to that branch assume the read-write apply role without going
  through any required-reviewer gate at all, unlike the default
  environment-only trust.
- `plan_workflows`/`apply_workflows` (default `[]`) — restrict trust to
  specific workflow file names (e.g. `"terraform-pr.yml"`), matched against
  the OIDC `job_workflow_ref` claim.

Also add `<repo> = module.<repo>.ci_role_arns` to the `ci_role_arns` output in
`outputs.tf`. Merge that PR, then read the new role's ARNs from that output
(e.g. `ci_role_arns["<repo>"].plan`/`.apply`) and set them as *that* repo's
own `TF_AWS_PLAN_ROLE_ARN`/`TF_AWS_APPLY_ROLE_ARN` Actions variables —
same shape as this repo's own wiring below, just for the other repo.

This is a normal reviewed PR through this repo's own plan-gated pipeline
([ADR-0003](docs/adr/0003-plan-gated-apply-pipeline.md)), not a hand-run
hand-run apply — see [ADR-0019](docs/adr/0019-move-per-repo-ci-roles-out-of-bootstrap.md)
for why, and for the one exception (`infra-terraform`'s own role pair,
still defined in `trust-root.tf`). Making this possible means this repo's own
`apply` role is granted IAM permissions to create/modify *other* repos'
role pairs — scoped to role names matching `*-plan`/`*-apply`, with an
explicit `Deny` (in `trust-root.tf`) preventing it from ever
touching its own `infra-terraform-plan`/`infra-terraform-apply` roles.

### Changing the state backend

Anything in `trust-root.tf` — the bucket and its settings, the OIDC
provider, `infra-terraform`'s own roles and their policies — is in this
repo's normal state, so every PR plan shows drift or changes to it. But CI's
apply role deliberately has no permission to change any of it
([ADR-0026](docs/adr/0026-merge-bootstrap-into-main-state.md)): a PR that
changes those resources will plan fine and then fail at apply with
`AccessDenied`. Land such a change by running `terraform apply` locally, with
admin credentials, against this same backend (`terraform init` with the
flags above), after the PR is reviewed. The bucket also has
`prevent_destroy = true`, so a plan that would delete or replace it errors
out.

## Authentication

Terraform authenticates to GitHub as a **GitHub App**, not a personal access
token ([ADR-0001](docs/adr/0001-github-app-auth.md)).

### One-time setup

1. In the `NerdIT-Tech` org, go to **Settings → Developer settings → GitHub
   Apps → New GitHub App**.
2. Give it a name (e.g. `nerdit-infra-terraform`), disable the webhook (not
   needed), and set these **repository permissions**:
   - **Administration**: Read & write (create/configure repos)
   - **Contents**: Read & write (branch protection, initial commit)
   - **Metadata**: Read-only (required baseline)
   - Add more later as this repo grows to manage more asset types (e.g.
     **Members**/**Administration** at the org level for teams, or
     **Organization administration** if this App will manage *other* Apps'
     installation repository access via `modules/github-app-installation`
     — TODO: confirm the exact permission GitHub requires for that call
     once it's actually exercised).
3. Create the App, note the **App ID**.
4. Generate a **private key** (downloads a `.pem` file) — store it somewhere
   outside this repo, e.g. a secrets manager or local path excluded from git.
5. Install the App on `NerdIT-Tech`, scoped to the repositories it should
   manage (or "All repositories" if that's simpler for an org-wide tool).
   Note the **Installation ID** (visible in the installation's URL).

### Running Terraform locally

The provider reads GitHub App credentials from the environment — they're
never written into `.tf`, `.tfvars`, or state:

```sh
export GITHUB_APP_ID="..."
export GITHUB_APP_INSTALLATION_ID="..."
# Contents, not a path -- and with real newlines replaced by literal `\n`
# (matches how the provider expects the CI secret's decoded content too).
export GITHUB_APP_PEM_FILE="$(awk 'BEGIN{ORS="\\n"} {print}' /path/to/private-key.pem)"

terraform init
terraform plan
```

## State

State lives in an S3 bucket, locked natively via S3's conditional-write
locking (`use_lockfile`, Terraform >= 1.10 — see `required_version` in
`versions.tf`) ([ADR-0010](docs/adr/0010-s3-state-backend.md), which
supersedes the earlier Actions-cache approach in
[ADR-0002](docs/adr/0002-local-state-via-actions-cache.md)). The bucket
and this repo's *own* AWS IAM role pair are defined in
[`trust-root.tf`](trust-root.tf), in this same config and state
([ADR-0026](docs/adr/0026-merge-bootstrap-into-main-state.md)); CI can plan
them but only a hand-run apply can change them. Every *other*
Terraform-consuming repo's role pair is created by this repo's own CI ([ADR-0019](docs/adr/0019-move-per-repo-ci-roles-out-of-bootstrap.md)
— see [Adding a Terraform-consuming repo](#adding-a-terraform-consuming-repo)).

`versions.tf`'s `backend "s3" {}` block is empty on purpose: bucket/region
are account-specific values supplied via `-backend-config` at
`terraform init` time, not hardcoded. Locally:

```sh
terraform init \
  -backend-config="bucket=<TF_STATE_BUCKET>" \
  -backend-config="key=terraform.tfstate" \
  -backend-config="region=<AWS_REGION>" \
  -backend-config="use_lockfile=true"
```

CI authenticates to AWS via GitHub Actions OIDC (`aws-actions/configure-aws-credentials`),
assuming one of two IAM roles defined in `trust-root.tf`:

- `TF_AWS_PLAN_ROLE_ARN` — read-only, used by `terraform-pr.yml` and by
  `terraform-apply.yml`'s `plan` job. Can't write state under any
  circumstances, so a PR plan can never corrupt it.
- `TF_AWS_APPLY_ROLE_ARN` — read-write, used only by `terraform-apply.yml`'s
  `apply` job, which only runs under the `production` environment gate.

### One-time AWS setup

1. Run the first apply by hand with admin AWS credentials, on local state:
   `terraform apply -target=aws_s3_bucket.terraform_state -target=aws_iam_openid_connect_provider.github_actions`
   then a full `terraform apply` (needs `TF_VAR_state_bucket_name` and the
   GitHub App env vars, see Authentication). This creates the bucket, the
   OIDC provider and this repo's role pair. Then add the empty `backend "s3"
   {}` init flags below and run `terraform init -migrate-state` to move
   that local state into the bucket it just created. (Only needed for a
   brand-new account — the live account was migrated per ADR-0026.)
2. Note the outputs: `state_bucket` and `infra_terraform_role_arns`.
3. **Settings → Secrets and variables → Actions → Variables**, add:
   - `AWS_REGION`
   - `TF_STATE_BUCKET` — `state_bucket` output
   - `TF_AWS_PLAN_ROLE_ARN` — `infra_terraform_role_arns.plan` output
   - `TF_AWS_APPLY_ROLE_ARN` — `infra_terraform_role_arns.apply` output

No AWS secrets are needed — auth is OIDC role assumption, not static keys.
`TF_STATE_BUCKET` doubles as the state bucket name input (see
the workflows' `TF_VAR_state_bucket_name` env var) — no separate variable
to add for that.

## CI/CD

Five workflows under `.github/workflows/`, plus Dependabot. Most of the
underlying logic — the composite actions `terraform-pr.yml`/
`terraform-apply.yml` call, and the reusable `workflow_call` workflows
`conventional-commits.yml`/`yaml-lint.yml`/`actionlint.yml` call — lives in
[`NerdIT-Tech/.github`](https://github.com/NerdIT-Tech/.github), pinned by
version tag (or commit SHA where no tag exists yet); see
[ADR-0021](docs/adr/0021-migrate-plan-apply-actions-to-shared-repo.md) for
why and what stayed local (`.github/actions/semantic-pull-request`).

- **`terraform-pr.yml`** — runs on every pull request that touches `*.tf`
  files: `fmt -check`, `validate`, TFLint, a Trivy config scan, then a
  read-only `terraform plan` posted/updated as a sticky PR comment and
  uploaded as a `tfplan` build artifact. Assumes the read-only AWS role, so
  it can never write state.
- **`terraform-apply.yml`** — runs on push to `main` and via manual
  `workflow_dispatch`.
  - `resolve-pr` checks whether the push is a merged PR; if so, `plan`
    reuses that PR's already-reviewed `tfplan` artifact instead of
    re-planning ([ADR-0004](docs/adr/0004-reuse-pr-plan-on-merge.md)).
    Otherwise it plans fresh.
  - `apply` runs under the `production` GitHub Environment (required
    reviewer approval) and applies the exact `tfplan` artifact, never a
    plan recomputed at apply time
    ([ADR-0003](docs/adr/0003-plan-gated-apply-pipeline.md)). As of
    [ADR-0019](docs/adr/0019-move-per-repo-ci-roles-out-of-bootstrap.md),
    this is the job that creates/updates every Terraform-consuming repo's
    AWS role pair *other than* `infra-terraform`'s own — its role is
    granted scoped `iam:*Role*`/`iam:*RolePolicy` permissions for that,
    with an explicit `Deny` (in `trust-root.tf`) blocking it from ever
    modifying its own `infra-terraform-plan`/`infra-terraform-apply` roles.
  - `cleanup-pr-comment` deletes the sticky plan comment from the PR once
    a merge-triggered apply succeeds
    ([ADR-0005](docs/adr/0005-sticky-pr-plan-comment.md)).
- **`conventional-commits.yml`** — lints the PR title (only) against
  [Conventional Commits](https://www.conventionalcommits.org/)
  ([ADR-0006](docs/adr/0006-conventional-commit-title-only.md)).
- **`yaml-lint.yml`** — lints every `*.yml`/`*.yaml` file in the repo
  against `.yamllint.yml` on PRs that touch one.
- **`actionlint.yml`** — lints `.github/workflows/**` and
  `.github/actions/**` with [`actionlint`](https://github.com/rhysd/actionlint)
  on PRs that touch either.
- **Dependabot** (`.github/dependabot.yml`) — weekly updates for Terraform,
  GitHub Actions, and devcontainer versions
  ([ADR-0007](docs/adr/0007-dependabot-scope.md)).

This repo merges PRs via **squash-merge only**
([ADR-0008](docs/adr/0008-squash-merge-only.md)).

### One-time repo setup for CI

In the repo's **Settings**:

1. **Settings → Environments** → create `production`, add required
   reviewers. This is what gates every apply.
2. **Settings → Secrets and variables → Actions** (repo-level, *not* under
   the `production` Environment from step 1 — see
   [ADR-0012](docs/adr/0012-plan-jobs-drop-production-environment.md) for
   why that distinction matters):
   - Secret `TF_GITHUB_APP_PEM` — the **base64** of the GitHub App private
     key file, not the raw PEM text: `base64 -w0 app-private-key.pem`.
     Pasting the raw multi-line PEM directly into the secret box is prone
     to newline mangling (GitHub API errors with `no decodeable PEM data
     found` if this happens) — base64 sidesteps that entirely.
   - Variable `TF_GITHUB_APP_ID` — the App ID.
   - Variable `TF_GITHUB_APP_INSTALLATION_ID` — the installation ID.
   - `AWS_REGION`, `TF_STATE_BUCKET`, `TF_AWS_PLAN_ROLE_ARN`,
     `TF_AWS_APPLY_ROLE_ARN` — see
     [One-time AWS setup](#one-time-aws-setup).
3. **Settings → General → Pull Requests** → set "Default commit message for
   squash merges" to **"Pull request title"**
   ([ADR-0008](docs/adr/0008-squash-merge-only.md)) — the one merge-related
   setting the `github_repository` resource doesn't expose, so it stays a
   manual one-time step even though the merge-method toggles below don't.

Everything else — branch protection requiring the `Plan` and `Lint PR
title` status checks, "Require branches to be up to date before merging",
and the squash-only merge-method toggles — is itself Terraform-managed via
`repositories.tf`'s `module "infra_terraform"` block, the same as every
other repo this org manages ([ADR-0023](docs/adr/0023-manage-infra-terraform-repo-via-normal-pipeline.md)).
It takes effect on this repo's own first `terraform apply`, not a manual
Settings step.

Once the first apply has run and the variables above are set, no further setup
is needed — the first `terraform apply` against the new backend starts from
an empty state and creates everything (including this repo's own settings).
