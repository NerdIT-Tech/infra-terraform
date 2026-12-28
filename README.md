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
  ([ADR-0005](docs/adr/0005-repository-module-and-profiles.md)).
- `modules/aws/tf-iams/` — reusable module wrapping one repo's plan/apply AWS
  IAM role pair: OIDC trust (branches, GitHub Actions environment, and/or
  specific workflow files) plus scoped Terraform state S3 access
  ([ADR-0004](docs/adr/0004-ci-role-trust.md)).
- `modules/aws/read-only-access/` — the operator user and read-only role
  that you view AWS through
  ([ADR-0011](docs/adr/0011-human-read-only-access.md)).
- `human-access.tf` — calls `modules/aws/read-only-access`. CI applies it, so
  it stays out of `trust-root.tf`. See
  [Signing in to AWS read-only](#signing-in-to-aws-read-only).
- `repositories.tf` — the repository list, `local.repositories`: one entry
  per repository this org manages, including `infra-terraform` itself, and
  one `module "repository"` call over it
  ([ADR-0005](docs/adr/0005-repository-module-and-profiles.md)).
- CI role pairs — a repo's AWS plan/apply IAM roles come from the optional
  `ci` argument on its `modules/github-repository` call (see
  [Adding a Terraform-consuming repo](#adding-a-terraform-consuming-repo),
  [ADR-0004](docs/adr/0004-ci-role-trust.md) and
  [ADR-0005](docs/adr/0005-repository-module-and-profiles.md)).
- `org.tf` — org settings, the owner's membership, and the `homelab` runner
  group. Environments, Actions variables and default-branch rulesets are
  inputs of the repository module; `terraform-drift.yml` opens an issue when
  live state drifts
  ([ADR-0005](docs/adr/0005-repository-module-and-profiles.md)).
- `providers.tf`, `versions.tf`, `variables.tf`, `outputs.tf` — root wiring.
- `trust-root.tf` — this repo's own state backend (S3 bucket, GitHub OIDC
  provider) and `infra-terraform`'s *own* plan/apply role pair. It lives in
  the same config and state as everything else
  ([ADR-0003](docs/adr/0003-state-and-trust-root.md)), but CI can
  only *plan* it, never apply it — see
  [Changing the state backend](#changing-the-state-backend).

### Adding a repository

Copy the `"servicenow-sdk-for-go"` entry in `local.repositories`
(`repositories.tf`), change its key to the new repository's name, and adjust
the other arguments. The key is the repository name. See
`modules/github-repository/variables.tf` for everything that's configurable,
such as visibility, topics, merge settings, and branch protection. Pick a
`profile` (`standard` when omitted, `adopted_legacy`, `terraform_iac`) and
state only what differs from it
([ADR-0005](docs/adr/0005-repository-module-and-profiles.md)).

That one entry is the whole change. The engineering team's push access
(`teams.tf`, [ADR-0008](docs/adr/0008-admin-bypass-and-break-glass.md)) and
the `ci_role_arns` output follow the list on their own. If the repository
already exists on GitHub, also add an `import` block in a temporary
`imports.tf` that targets `module.repository["<name>"].github_repository.this`.
Delete the block once its apply lands and a later plan is clean.

Don't rename an entry's key without a `moved` block: the key is the state
address, so a rename plans a destroy, and the destroy gate fails the plan
([ADR-0006](docs/adr/0006-repository-destroy-gate.md)).

Elsewhere in the root config, refer to a repo as
`module.repository["<name>"].name`, never as a string: a typo then fails the
plan instead of naming a repo that doesn't exist.

### App installation access

GitHub Apps can't be created via Terraform, and this repo no longer manages
which repos an installed App can access. Do that by hand in the GitHub UI
(**Settings → Installations → Configure**). The module that used to manage
it was never called, so it was deleted.

### Adding a Terraform-consuming repo

Only relevant for a repo that runs its *own* Terraform against this org's
shared state bucket (today: `gitops`) — not every repo managed above needs
this. Set `ci` in the repo's entry in `repositories.tf` (see gitops's
entry): `github_owner = var.github_owner`, `oidc_provider_arn`,
`state_bucket_arn` (as gitops does, from `trust-root.tf`), and a `config`
with its `state_keys` and, optionally, the settings below; never set `repo_name`,
the module supplies it from its own name
([ADR-0005](docs/adr/0005-repository-module-and-profiles.md)):

- `plan_environment`/`apply_environment` if that repo's jobs declare a
  GitHub Actions environment other than `"production"` — see
  [ADR-0004](docs/adr/0004-ci-role-trust.md).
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

The `ci_role_arns` output in `outputs.tf` picks up the repo on its own. Merge
that PR, then read the new role's ARNs from that output
(e.g. `ci_role_arns["<repo>"].plan`/`.apply`) and set them as *that* repo's
own `TF_AWS_PLAN_ROLE_ARN`/`TF_AWS_APPLY_ROLE_ARN` Actions variables —
same shape as this repo's own wiring below, just for the other repo.

This is a normal reviewed PR through this repo's own plan-gated pipeline
([ADR-0002](docs/adr/0002-plan-gated-apply.md)), not a hand-run
apply — see [ADR-0004](docs/adr/0004-ci-role-trust.md)
for why, and for the one exception (`infra-terraform`'s own role pair,
still defined in `trust-root.tf`). Making this possible means this repo's own
`apply` role is granted IAM permissions to create/modify *other* repos'
role pairs — scoped to role names matching `*-plan`/`*-apply`, with an
explicit `Deny` preventing it from ever
touching its own `infra-terraform-plan`/`infra-terraform-apply` roles.
`modules/aws/tf-iams` builds that grant (`manager_grant`), and
`trust-root.tf` attaches it, so changing it still needs a hand-apply.

### Changing the state backend

Anything in `trust-root.tf` — the bucket and its settings, the OIDC
provider, `infra-terraform`'s own roles and their policies — is in this
repo's normal state, so every PR plan shows drift or changes to it. But CI's
apply role deliberately has no permission to change any of it
([ADR-0003](docs/adr/0003-state-and-trust-root.md)): a PR that
changes those resources will plan fine and then fail at apply with
`AccessDenied`. Land such a change by running `tofu apply` locally, with
admin credentials, against this same backend (`tofu init` with the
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
     **Members**/**Administration** at the org level for teams).
3. Create the App, note the **App ID**.
4. Generate a **private key** (downloads a `.pem` file) — store it somewhere
   outside this repo, e.g. a secrets manager or local path excluded from git.
5. Install the App on `NerdIT-Tech`, scoped to the repositories it should
   manage (or "All repositories" if that's simpler for an org-wide tool).
   Note the **Installation ID** (visible in the installation's URL).

### Running Terraform locally

OpenTofu (`tofu`) runs this configuration, not the `terraform` CLI, which
stops with "Unsupported block type"
([ADR-0013](docs/adr/0013-opentofu.md)). The devcontainer installs it.

The provider reads GitHub App credentials from the environment — they're
never written into `.tf`, `.tfvars`, or state:

```sh
export GITHUB_APP_ID="..."
export GITHUB_APP_INSTALLATION_ID="..."
# Contents, not a path -- and with real newlines replaced by literal `\n`
# (matches how the provider expects the CI secret's decoded content too).
export GITHUB_APP_PEM_FILE="$(awk 'BEGIN{ORS="\\n"} {print}' /path/to/private-key.pem)"

tofu init
tofu plan
```

## State

State lives in an S3 bucket, locked natively via S3's conditional-write
locking (`use_lockfile`, OpenTofu >= 1.10 — see `required_version` in
`versions.tf`) ([ADR-0003](docs/adr/0003-state-and-trust-root.md)). The bucket
and this repo's *own* AWS IAM role pair are defined in
[`trust-root.tf`](trust-root.tf), in this same config and state
([ADR-0003](docs/adr/0003-state-and-trust-root.md)); CI can plan
them but only a hand-run apply can change them. Every *other*
Terraform-consuming repo's role pair is created by this repo's own CI ([ADR-0004](docs/adr/0004-ci-role-trust.md)
— see [Adding a Terraform-consuming repo](#adding-a-terraform-consuming-repo)).

`versions.tf`'s `backend "s3" {}` block is empty on purpose: bucket/region
are account-specific values supplied via `-backend-config` at
`tofu init` time, not hardcoded. Locally:

```sh
tofu init \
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
   `tofu apply -target=aws_s3_bucket.terraform_state -target=aws_iam_openid_connect_provider.github_actions`
   then a full `tofu apply` (needs `TF_VAR_state_bucket_name` and the
   GitHub App env vars, see Authentication). This creates the bucket, the
   OIDC provider and this repo's role pair. Then add the empty `backend "s3"
   {}` init flags below and run `tofu init -migrate-state` to move
   that local state into the bucket it just created. (Only needed for a
   brand-new account; the live account is already migrated.)
2. Note the outputs: `state_bucket` and `infra_terraform_role_arns`.
3. **Settings → Secrets and variables → Actions → Variables**, add:
   - `AWS_REGION`
   - `TF_STATE_BUCKET` — `state_bucket` output
   - `TF_AWS_PLAN_ROLE_ARN` — `infra_terraform_role_arns.plan` output
   - `TF_AWS_APPLY_ROLE_ARN` — `infra_terraform_role_arns.apply` output

No AWS secrets are needed — auth is OIDC role assumption, not static keys.
`TF_STATE_BUCKET` doubles as the state bucket name input: the
`.github/actions/terraform-job` action exports it as
`TF_VAR_state_bucket_name`, so you don't add a separate variable for it.

## Signing in to AWS read-only

To view the AWS account, sign in as the `operator` IAM user and switch to the
`read-only` role, not as the root user. The role carries the AWS managed
`ReadOnlyAccess` policy, so it can't change anything; every change still goes
through a PR here. Terraform never holds the user's password or MFA device
([ADR-0011](docs/adr/0011-human-read-only-access.md)).

Set it up once, in this order:

1. If nobody has applied them yet, apply CI's read-only access grants by
   hand. `modules/aws/read-only-access` builds them, and `trust-root.tf`
   attaches them to CI's roles (added in
   [#208](https://github.com/NerdIT-Tech/infra-terraform/pull/208); see
   [Changing the state backend](#changing-the-state-backend)). You do this
   once. CI's apply role can't create the user and role until those grants
   exist.
2. After CI applies the PR that adds `human-access.tf`, sign in to the AWS
   console as root. In **IAM → Users → operator → Security credentials**,
   set a console password and assign an MFA device.
3. Sign in to the console as `operator`, with the password and MFA code.
4. Open the `switch_role_url` from the `read_only_access` output
   (`tofu output read_only_access`), and choose **Switch Role**.

After setup, repeat only steps 3 and 4. Sessions in the role last one hour.

### Revoking read-only access

To remove the operator user and the read-only role, follow these steps:

1. Sign in to the AWS console as root. In
   **IAM → Users → operator → Security credentials**, delete the console
   password, and deactivate and delete the MFA device.
2. Open a PR that removes `module "read_only_access"` from `human-access.tf`,
   the `read_only_access` output from `outputs.tf`, and the two
   `module.read_only_access.manager_grant` entries from `trust-root.tf`. CI's
   plan shows the user, its policy, the role, the attachment, and CI's two
   grant policies being deleted.
3. After the PR merges, CI's apply can delete the user and role, but it fails
   with `AccessDenied` on its own grant policies. Finish by applying by hand
   (see [Changing the state backend](#changing-the-state-backend)).

The root step comes first because CI's apply role is denied every credential
action, and IAM refuses to delete a user that still has a password or MFA
device ([ADR-0011](docs/adr/0011-human-read-only-access.md)).

## CI/CD

The workflows under `.github/workflows/`, plus Dependabot. Most of the
underlying logic — the composite actions `terraform-pr.yml`/
`terraform-apply.yml` call, and the reusable `workflow_call` workflows
`conventional-commits.yml`/`yaml-lint.yml`/`actionlint.yml` call — lives in
[`NerdIT-Tech/actions`](https://github.com/NerdIT-Tech/actions), pinned by
version tag (or commit SHA where no tag exists yet); see
[ADR-0007](docs/adr/0007-shared-composite-actions.md) for
why and what stayed local (`.github/actions/semantic-pull-request` and
`.github/actions/terraform-job`).

Every job that runs Terraform against state starts with the local
`.github/actions/terraform-job` action. Given `role: plan` or `role: apply`,
it installs the version in `.opentofu-version`, exports the GitHub App
credentials and `TF_VAR_state_bucket_name` to later steps, assumes the
matching AWS role, and runs `tofu init`. To upgrade OpenTofu, change
`.opentofu-version`, which must name an exact version within `versions.tf`'s
`required_version`, and the `opentofu` feature's version in
`.devcontainer/devcontainer.json`. Local runs with `tenv` or `tofuenv` read the same file.

- **`terraform-pr.yml`** — runs on every pull request, and skips the work
  when no Terraform-related file changed: `fmt -check`, `validate`, TFLint, a Trivy config scan, then a
  read-only `tofu plan` posted/updated as a sticky PR comment and
  uploaded as a `tfplan` build artifact. Assumes the read-only AWS role, so
  it can never write state. It plans only while the PR holds the plan lock;
  otherwise `Plan` fails and the sticky comment says why (see
  [Planning a Terraform change](#planning-a-terraform-change)).
- **`terraform-plan-command.yml`** — handles the `/plan` and `/unlock` PR
  comments, and releases the plan lock when its holder PR closes unmerged
  ([ADR-0010](docs/adr/0010-plan-lock.md)).
- **`terraform-apply.yml`** — runs on push to `main` and via manual
  `workflow_dispatch`.
  - `resolve-pr` checks whether the push is a merged PR; if so, `plan`
    reuses that PR's already-reviewed `tfplan` artifact instead of
    re-planning ([ADR-0002](docs/adr/0002-plan-gated-apply.md)).
    Otherwise it plans fresh.
  - `apply` runs under the `production` GitHub Environment (required
    reviewer approval) and applies the exact `tfplan` artifact, never a
    plan recomputed at apply time
    ([ADR-0002](docs/adr/0002-plan-gated-apply.md)). This is also
    the job ([ADR-0004](docs/adr/0004-ci-role-trust.md)) that creates/updates every Terraform-consuming repo's
    AWS role pair *other than* `infra-terraform`'s own — its role is
    granted scoped `iam:*Role*`/`iam:*RolePolicy` permissions for that,
    with an explicit `Deny` (`DenySelfModification`) blocking it from ever
    modifying its own `infra-terraform-plan`/`infra-terraform-apply` roles.
  - A successful apply releases the merged PR's plan lock. A
    `workflow_dispatch` apply releases it whoever holds it
    ([ADR-0010](docs/adr/0010-plan-lock.md)).
  - `cleanup-pr-comment` deletes the sticky plan comment from the PR once
    a merge-triggered apply succeeds
    ([ADR-0002](docs/adr/0002-plan-gated-apply.md)).
- **`guards.yml`** — on every PR, runs the
  `.github/scripts` unit tests and the guard scripts. The guards check that
  the repo's files agree with each other: infra-terraform's own role trust
  matches `terraform-apply.yml`
  ([ADR-0004](docs/adr/0004-ci-role-trust.md)), the module profiles' required
  status checks match workflow job names, and apply paths stay inside the
  Terraform-changed filter ([ADR-0002](docs/adr/0002-plan-gated-apply.md)).
  Each guard reads the files through one model,
  `.github/scripts/repo_contract.py`. Its job is a required check, so it
  has no path filter: a required check that never starts blocks the merge.
- **`conventional-commits.yml`** — lints the PR title (only) against
  [Conventional Commits](https://www.conventionalcommits.org/)
  ([ADR-0009](docs/adr/0009-pr-title-is-the-commit.md)).
- **`yaml-lint.yml`** — lints every `*.yml`/`*.yaml` file in the repo
  against `.yamllint.yml` on PRs that touch one.
- **`actionlint.yml`** — lints `.github/workflows/**` and
  `.github/actions/**` with [`actionlint`](https://github.com/rhysd/actionlint)
  on PRs that touch either.
- **Dependabot** (`.github/dependabot.yml`) — weekly updates for Terraform,
  GitHub Actions, and devcontainer versions.

### Planning a Terraform change

Only one PR that changes Terraform files can hold a plan at a time
([ADR-0010](docs/adr/0010-plan-lock.md)). The files are those listed in
`.github/terraform-changed-filter.yml`. Pushing to such a PR doesn't plan it.

1. Comment `/plan` on the PR. You need write access. This takes the plan
   lock and re-runs the PR's `Terraform PR` workflow, which then plans.
2. While your PR holds the lock, each push re-plans it.
3. Merging releases the lock once the apply succeeds. Closing the PR
   without merging also releases it.

If another PR holds the lock, `/plan` replies with its number and `Plan`
stays red. Wait for that PR to merge or close, update your branch, and
comment `/plan` again.

To free a lock that nothing will release, comment `/unlock` on any PR.
Examples: the holder dropped its Terraform changes before merging, or its
apply failed. As a last resort, delete `<state key>.planlock` from the
state bucket.

This repo merges PRs via **squash-merge only**
([ADR-0009](docs/adr/0009-pr-title-is-the-commit.md)).

### One-time repo setup for CI

In the repo's **Settings**:

1. **Settings → Environments** → create `production`, add required
   reviewers. This is what gates every apply.
2. **Settings → Secrets and variables → Actions** (repo-level, *not* under
   the `production` Environment from step 1 — see
   [ADR-0004](docs/adr/0004-ci-role-trust.md) for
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
   ([ADR-0009](docs/adr/0009-pr-title-is-the-commit.md)) — the one merge-related
   setting the `github_repository` resource doesn't expose, so it stays a
   manual one-time step even though the merge-method toggles below don't.

Everything else — branch protection and its required status checks,
"Require branches to be up to date before merging",
and the squash-only merge-method toggles — is itself Terraform-managed via
the `"infra-terraform"` entry in `repositories.tf`, the same as every
other repo this org manages ([ADR-0005](docs/adr/0005-repository-module-and-profiles.md)).
It takes effect on this repo's own first `tofu apply`, not a manual
Settings step.

Once the first apply has run and the variables above are set, no further setup
is needed — the first `tofu apply` against the new backend starts from
an empty state and creates everything (including this repo's own settings).
