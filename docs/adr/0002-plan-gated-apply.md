# ADR-0002: Every apply runs a reviewed, frozen plan behind an approval gate

**Status:** Accepted

## Decision

- `terraform-apply.yml` applies only a saved `tfplan` file, never a plan
  recomputed at apply time. The `apply` job runs under the `production`
  environment, which needs a reviewer's approval.
- On a merged PR, the `plan` job reuses that PR's reviewed `tfplan` artifact
  (found by `resolve-pr`). A direct push or `workflow_dispatch` has no PR and
  plans fresh. A stale saved plan fails the apply; it is never silently
  replanned.
- `terraform-pr.yml` runs on **every** PR, so the required `Plan` check
  always reports. Its jobs skip the Terraform steps when
  `.github/terraform-changed-filter.yml` finds no Terraform change. A
  Terraform-changing PR plans only while it holds the plan lock (ADR-0010).
- That filter must cover every path in `terraform-apply.yml`'s
  `on.push.paths`, so every PR that triggers an apply was planned. Both list
  `.terraform-version` and `.github/actions/terraform-job/**`, because they
  change how every plan and apply runs (ADR-0007).
- Neither lists `terraform-apply.yml` itself. A PR that changes only a
  workflow, including the apply workflow, doesn't plan and doesn't apply.
- Concurrency: applies share group `terraform-apply` and are never
  cancelled. PR plans use `terraform-plan-<ref>` and cancel stale runs.
  Drift uses `terraform-drift`. Apply waits up to 5 minutes for the S3 lock.

## Why

PR review approves code, not plan output. The gate forces someone to read the
exact plan that will run against production, and reusing the PR's plan closes
the gap between what was reviewed and what is applied.

## Rejected alternatives

- **Re-plan after approval or after merge:** the applied plan could differ
  from the reviewed one.
- **Fall back to a fresh plan when the saved one is stale:** hides the change
  that made it stale.
- **Path-filter the PR workflow:** a required check that doesn't run blocks
  the merge forever.
- **One concurrency group for everything:** a push cancels a running apply.
- **Trigger an apply when `terraform-apply.yml` changes:** the PR plan runs
  `terraform-pr.yml`, not the edited apply workflow, so it tests nothing
  about the change. It also turned every action version bump into a
  production apply that needs the plan lock and an approval. Dependabot
  opens most of those PRs, and its runs can't read the GitHub App key
  (#303), so their plans couldn't pass at all.

## Tripwires

- Don't remove the `tfplan` upload in `terraform-pr.yml`. Merges would
  silently fall back to fresh plans.
- The `main` ruleset requires branches to be up to date before merging,
  which keeps reused PR plans from going stale. The module sets this only
  when a profile lists required checks, so a profile without any loses it.
  An entry that sets `policy.strict_required_status_checks = false` loses it
  too, so never set that on a repo that reuses PR plans.
- A stale-plan apply failure is fixed with a `workflow_dispatch` of
  `terraform-apply.yml`.
- A change to `terraform-apply.yml` first runs at the next Terraform
  merge. If that apply breaks, check the workflow change first.
  Don't add the file back to `on.push.paths`: the `guards` workflow then
  requires it in the filter, and every PR that edits it plans and applies
  again.
- Adding an apply path without covering it in the filter fails the
  `guards` workflow (`.github/scripts/check-terraform-paths.py`).
- `.github/scripts/terraform_changed.py` is the only reader of the filter
  besides `dorny/paths-filter`, and models its glob matching. A pattern
  that uses syntax the script doesn't model fails the `guards` workflow,
  so extend the script first.
- Don't add another workflow to the `terraform-apply` concurrency group: it
  can replace a pending apply.
- `terraform-release-lock` deletes the lock whoever owns it. A cancelled PR
  plan can therefore remove a running apply's lock. The fix belongs in
  `NerdIT-Tech/.github`.
- The PR's sticky plan comment (`<!-- terraform-plan -->`) is deleted after a
  successful apply and kept when the apply fails.
- Required check names in the module's profiles are tested against job
  names (`check-required-checks.py`, in the `guards` workflow). Renaming a
  job updates both. Names that an entry in `repositories.tf` sets aren't
  tested: if you rename one of those jobs, update the entry in the same PR,
  or the check never reports and blocks every merge. A job that calls a reusable workflow reports as
  `<caller job> / <called job>`, so the profile requires
  `Lint PR title / Lint PR title`. The called job's name
  lives in `NerdIT-Tech/.github` and isn't checked: if it changes, bump the
  pinned SHA and the profile in the same PR.
- `guards.yml` runs on every PR because its `Check repo contract` job is a
  required check on infra-terraform. Don't give it a path filter: a
  required check that never starts blocks the merge.
- infra-terraform requires the `Format, validate, lint, scan` job as well as
  `Plan`. `Plan` needs that job, so a lint failure skips `Plan`, and GitHub
  might not block a merge on a skipped check. Don't add `if: always()` to
  `Plan` instead: it adds a failure path to a job that holds AWS
  credentials.
