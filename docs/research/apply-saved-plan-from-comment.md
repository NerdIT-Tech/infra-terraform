# Applying a PR's saved plan from a comment-triggered run

Research for [#231](https://github.com/NerdIT-Tech/infra-terraform/issues/231),
a child of the CI hardening map
[#221](https://github.com/NerdIT-Tech/infra-terraform/issues/221).

**Question:** can a comment-triggered workflow (`issue_comment` on a PR,
running from `main`) safely apply that PR's saved `tfplan` under the
`production` environment? This is the Atlantis-style flow: `/apply` runs
during the PR, and the merge follows the apply.

This file states facts and their sources. It doesn't decide whether to adopt
`/apply`.

## Sources

Terraform behavior is cited from HashiCorp docs and, where the docs are
silent, from the Terraform source on `main` (fetched 2026-12-18):

- [T1] [`terraform apply` command](https://developer.hashicorp.com/terraform/cli/commands/apply)
- [T2] [`terraform plan` command](https://developer.hashicorp.com/terraform/cli/commands/plan)
- [T3] [Dependency lock file](https://developer.hashicorp.com/terraform/language/files/dependency-lock)
- [T4] [Running Terraform in automation (tutorial)](https://developer.hashicorp.com/terraform/tutorials/automation/automate-terraform)
- [T5] [JSON output format](https://developer.hashicorp.com/terraform/internals/json-format)
- [T6] [`local-exec` provisioner](https://developer.hashicorp.com/terraform/language/resources/provisioners/local-exec)
- [S1] [`internal/backend/local/backend_local.go`, `localRunForPlanFile`](https://github.com/hashicorp/terraform/blob/main/internal/backend/local/backend_local.go)
- [S2] [`internal/command/meta_backend.go`, `BackendForLocalPlan`](https://github.com/hashicorp/terraform/blob/main/internal/command/meta_backend.go)
- [S3] [`internal/plans/planfile/` (`reader.go`, `writer.go`, `tfplan.go`, `config_snapshot.go`)](https://github.com/hashicorp/terraform/tree/main/internal/plans/planfile)
- [S4] [`internal/configs/configload/loader_snapshot.go`, `NewLoaderFromSnapshot`](https://github.com/hashicorp/terraform/blob/main/internal/configs/configload/loader_snapshot.go)

GitHub behavior:

- [G1] [Events that trigger workflows](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows)
- [G2] [Deployments and environments](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments)
- [G3] [Managing environments for deployment](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)
- [G4] [OpenID Connect reference](https://docs.github.com/en/actions/reference/security/oidc)
- [G5] [REST: commit statuses](https://docs.github.com/en/rest/commits/statuses)
- [G6] [REST: check runs](https://docs.github.com/en/rest/checks/runs)
- [G7] [Available rules for rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets)
- [G8] [Workflow syntax: `permissions`](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax)
- [G9] [`GITHUB_TOKEN`](https://docs.github.com/en/actions/concepts/security/github_token)
- [G10] [REST: merge a pull request](https://docs.github.com/en/rest/pulls/pulls#merge-a-pull-request)
- [G11] [`actions/download-artifact`](https://github.com/actions/download-artifact)
- [A1] [Atlantis command requirements](https://www.runatlantis.io/docs/command-requirements)

Repo context: `.github/workflows/terraform-apply.yml`, `terraform-pr.yml`,
`terraform-plan-command.yml`, `.github/actions/terraform-job/action.yml`,
ADR-0002, ADR-0004, ADR-0010, and commit `98db1b2` (#230), which limits
`production` to deployments from `main`. Live settings were read with
`gh api` on 2026-12-18 (read only).

## 1. Does `terraform apply <planfile>` work after `init` on `main`'s code?

**Short answer:** yes, as long as the Terraform version, the provider lock
file, and the workspace match the plan. Terraform then applies the
configuration stored inside the plan, not `main`'s files.

### What a plan file is

- A saved plan is a zip archive. It holds `tfplan` (planned changes and
  metadata), `tfstate` (the prior state), `tfstate-prev`, a `tfconfig/`
  directory with a snapshot of every module's source, and a copy of
  `.terraform.lock.hcl` [S3 `writer.go`, `reader.go`, `config_snapshot.go`].
- HashiCorp's docs say the file "_does_ contain your full configuration, all
  of the values associated with planned changes", plus plan options and input
  variables, and stores sensitive values in cleartext [T2].
- With a saved plan, "you cannot specify any additional planning modes or
  options", and Terraform applies "without prompting you for confirmation"
  [T1].

### Configuration and modules

- On apply, Terraform loads configuration from the snapshot in the plan:
  "A plan file has a snapshot of configuration embedded inside it, which is
  used instead of whatever configuration might be already present in the
  filesystem" [S1, `localRunForPlanFile`].
- The snapshot loader "cannot install modules" [S4]. Local and remote modules both come
  from the snapshot, so `main`'s `modules/` directory doesn't matter at apply
  time.
- Consequence: checking out `main` and running `init` doesn't make the apply
  run `main`'s configuration. The current merge path already works this way:
  `terraform-apply.yml` checks out `main` and applies the PR's artifact.

### Terraform version

- The plan records the Terraform version that created it. Reading it fails
  with "plan files cannot be transferred between different Terraform
  versions" when the versions differ [S3, `tfplan.go`]. HashiCorp's
  automation guide says the same: "An error will be produced if Terraform or
  any plugins are upgraded between creating and applying a plan" [T4].
- `terraform-job` installs the version in `.terraform-version` from the job's
  checkout. A comment run checks out `main`, so a PR that changes
  `.terraform-version` can't be applied this way until `main` has the same
  version.

### Provider lock file

- `terraform init` verifies each provider package against the lock file's
  checksums and fails on a mismatch [T3].
- At apply, Terraform compares the working directory's lock file with the
  copy in the plan. If they differ, it fails with "Inconsistent dependency
  lock file … A saved plan can be applied only to the same configuration it
  was created from" [S1]. It also checks that the current locks satisfy the
  configuration in the snapshot [S1].
- Consequence: a PR that changes `.terraform.lock.hcl` (a provider upgrade,
  or a new provider) fails to apply after `init` on `main`. A PR that leaves
  the lock file alone passes this check.
- The automation guide also assumes apply runs on the same OS and CPU
  architecture as the plan [T4]. Both jobs use `ubuntu-latest`.

### Backend and state

- The backend comes from the plan, not from the working directory's `init`.
  `BackendForLocalPlan` checks that the current workspace equals the
  planned workspace, then builds the backend from the type and configuration
  recorded in the plan [S2]. Credentials still come from the job's
  environment (the assumed AWS role).
- Terraform rejects a plan whose prior state has a different lineage ("Saved
  plan does not match the given state") or a different serial ("Saved plan is
  stale … the state was changed by another operation after the plan was
  created") [S1].
- The automation guide says Terraform can't tell whether plan and apply
  credentials reach the same resources; keeping them consistent is the
  operator's job [T4].

## 2. What can a crafted plan file do?

The threat: someone who can push a branch controls that PR's `Terraform PR`
run, so they control the `tfplan` artifact it uploads.

### Who controls the artifact

- A `pull_request` run uses `GITHUB_SHA` = the PR's merge commit and
  `GITHUB_REF` = `refs/pull/N/merge` [G1]. The workflow file and the steps
  come from the PR's code, so a same-repo PR can change `terraform-pr.yml`
  to upload any file named `tfplan` (inference from [G1] and the workflow).
- `terraform-plan-command.yml` refuses fork PRs, but anyone with push access
  to the repo can open a same-repo PR.
- A comment workflow downloads another run's artifact with a token that has
  `actions: read`, given as `github-token` plus `run-id` [G11]. The artifact
  carries no proof of which workflow file or commit produced it beyond the run
  it belongs to.

### What the file can contain and do

- **Arbitrary configuration.** Apply runs the snapshot configuration in the
  file [S1], not the PR's reviewed files and not `main`'s files. A crafted
  plan can carry configuration that differs from the PR diff.
- **Code execution on the runner.** `local-exec` "Invokes an executable on
  the local machine", and provisioners run during apply, after create or on
  destroy [T6]. `local-exec` and `terraform_data` are built in, so they need
  no lock-file entry and pass the lock check in section 1. The apply job
  holds the apply role's AWS credentials, the GitHub App key
  (`TF_GITHUB_APP_PEM`), and its `GITHUB_TOKEN`.
- **Providers.** Only providers in the lock file can run, because the
  plan's lock copy must equal the working directory's lock [S1]. A crafted
  plan can't add a provider that `main` doesn't lock. It can still configure
  locked providers (the `provider` blocks are in the snapshot).
- **Backend.** The backend settings come from the plan [S2]. A crafted plan
  can name a different bucket or key. The apply role is scoped to this repo's
  state keys (ADR-0004), which limits where that can write.
- **Staleness check.** The lineage and serial check [S1] compares values
  inside the file. The plan role can read state (ADR-0003), so an attacker
  can copy the current lineage and serial into a crafted file.

### Can `terraform show -json` checks be trusted?

- `terraform show -json` reads the same file, so its output reflects what
  apply will do with that file. It is not an independent check of
  provenance.
- The JSON has `resource_changes`, `prior_state`, and `configuration`, and
  `configuration` lists each resource's `provisioners` [T5]. But the
  configuration part describes structure, not values: expressions appear
  unevaluated as `references`, `constant_value` appears only when an
  expression has no references, `dynamic` block contents are omitted, and
  provisioner connection info is omitted [T5].
- `check-no-destroy.py` reads `resource_changes`. It doesn't inspect
  `configuration`, provisioners, the backend, or the embedded snapshot.
- A plan file is a zip with a `tfconfig/` directory [S3]. Comparing that
  snapshot (and the embedded lock file) byte for byte with the PR head
  commit's files is possible with standard zip tools. HashiCorp doesn't
  document this layout as a stable interface; it is source-level detail.

## 3. A required check that passes only after a successful apply

### What GitHub offers

- **Commit statuses.** `POST /repos/{owner}/{repo}/statuses/{sha}` sets a
  status with a `context` label on any SHA. "Users with push access in a
  repository can create commit statuses" [G5]. The `statuses` permission
  scope covers commit statuses for `GITHUB_TOKEN` [G8].
- **Check runs.** Only GitHub Apps can create check runs; "OAuth apps and
  authenticated users … are not able to create them" [G6]. `GITHUB_TOKEN` is
  "a GitHub App installation access token" [G9], and `checks: write` "permits
  an action to create a check run" [G8]. `head_sha` is a required input [G6].
- **Rulesets.** "Required status checks can be checks or statuses" [G7]. A
  rule can name an expected source app. Without one, "any person or
  integration with write access" can set the check's state [G7].
- **Merge guard.** The merge API takes a `sha` that "pull request head must
  match to allow merge", and returns 409 otherwise [G10].

### How it applies to an `issue_comment` run

- An `issue_comment` run has `GITHUB_SHA` = the last commit on the default
  branch [G1]. The job's own check runs therefore report against `main`'s
  commit, not the PR head (inference from [G1]). A required check on the PR
  head needs an explicit status or check run with `sha`/`head_sha` set to the
  PR head commit.
- The workflow must use the head SHA the plan was built from, not the head at
  comment time, or a push after the plan could inherit the status. Today
  `terraform-plan-command.yml` reads `headRefOid` from `gh pr view`.
- Events from `GITHUB_TOKEN` don't start new workflow runs, except
  `workflow_dispatch`, `repository_dispatch`, and some `pull_request` types
  [G9]. A status set by the comment run won't trigger other workflows.

### Current repo settings (read 2026-12-18)

- The `main` ruleset requires `Plan`, `Lint PR title / Lint PR title`, and
  `Check repo contract`, with no expected source app, and
  `strict_required_status_checks_policy: true`.
- With no expected source, anyone with write access can post a passing
  status under a required context name [G7].
- Strict mode means the branch must be up to date with `main` before merge
  [G7]. If `main` moves after an apply, updating the PR creates a new head
  commit with no status. A plan for that commit against the applied state
  would show no changes for the PR's own resources.

### Atlantis's equivalent

- Atlantis offers `approved`, `mergeable`, and `undiverged` apply
  requirements. `undiverged` blocks an apply "if there are any changes on the
  base branch since the most recent plan" [A1].
- If `atlantis/apply` is itself a required check, Atlantis needs a flag so
  its `mergeable` test skips that check; otherwise the check blocks its own
  apply [A1]. The same circularity applies here if the post-apply status is
  required and the `/apply` workflow tests mergeability.

## 4. Do the `environment:production` subject and the `main` branch policy hold for `issue_comment`?

**Short answer:** yes. Both pass, because they key on `main`, and an
`issue_comment` run always runs from `main`.

- An `issue_comment` run uses the workflow file from the default branch,
  with `GITHUB_REF` = the default branch [G1].
- "The deployment branch or tag rule is matched against the `GITHUB_REF` of
  the workflow run" [G2]. `production` allows only `main` (commit `98db1b2`;
  live: one `branch_policy` rule, pattern `main`). So a job in the comment run
  that declares `environment: production` passes the branch policy.
- When a job references an environment, the OIDC subject is
  `repo:ORG/REPO:environment:NAME`, and it replaces the `pull_request` and
  `ref:` forms [G4]. The apply role trusts that subject (ADR-0004,
  `modules/aws/tf-iams/main.tf`). The job gets the apply role regardless of
  trigger event.
- The branch policy doesn't distinguish events. Any workflow on `main`, on
  any trigger, can declare `production`. What runs in that job comes from
  `main`'s workflow file, but section 2 shows the applied configuration comes
  from the artifact.
- A job that references an environment "must follow any protection rules for
  the environment before running" [G3]. Live `production` has only the
  `branch_policy` rule: no required reviewers and no wait timer. ADR-0002
  describes `production` as needing a reviewer's approval; the live
  environment doesn't enforce that today.
- `prevent_self_review` blocks "users who initiate a deployment" from
  approving it [G2]. With one maintainer, enabling it would block every
  deployment.

## Implications for the decision

- **The mechanics work.** `init` on `main` plus `apply tfplan` succeeds when
  the PR doesn't change `.terraform-version` or `.terraform.lock.hcl`. PRs
  that change either need another path, such as merging first or a version
  bump PR that applies after merge.
- **The artifact is the trust boundary.** The applied configuration is what
  the file contains, not what was reviewed. Any `/apply` design must bind the
  file to the reviewed head commit, for example by comparing the embedded
  `tfconfig/` and lock file with that commit, or by planning inside a trusted
  run instead of downloading the PR run's artifact. A JSON check of
  `resource_changes` alone doesn't stop provisioners or a changed backend.
- **The same exposure exists today, one step later.** The merge path in
  `terraform-apply.yml` downloads the PR run's artifact too. Merge requires
  the workflow change to be in the reviewed diff, which `/apply` removes as a
  gate unless the design adds one.
- **The push-triggered apply conflicts with apply-before-merge.** After
  `/apply` writes state, the merge push would reuse the same PR plan and fail
  with "Saved plan is stale" [S1]. `terraform-apply.yml` would need to detect
  an already-applied PR, and ADR-0002 and ADR-0010 (lock release on apply)
  would need updates.
- **The required-check signal is forgeable as configured.** Required checks
  have no expected source, so a write-access user can post the context by
  hand. A GitHub App source, or `GITHUB_TOKEN` check runs with the GitHub
  Actions app as the expected source, narrows that.
- **Strict up-to-date merges interact with apply-before-merge.** A PR whose
  base moves after apply needs a new commit, a new plan, and a new status
  before it can merge.
- **The `main` branch policy isn't a gate for `/apply`.** It already passes
  for comment runs. Approval would come from environment reviewers, which
  `production` lacks today, or from checks inside the workflow (commenter
  permission, PR approval, plan lock holder).
- **Concurrency.** ADR-0002 forbids adding another workflow to the
  `terraform-apply` group, so a `/apply` job needs its own serialization or a
  change to that rule. The S3 state lock and the plan lock (ADR-0010) still
  apply.
