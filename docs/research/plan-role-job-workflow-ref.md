# Research: restrict the plan role by `job_workflow_ref`

Research for [#240](https://github.com/NerdIT-Tech/infra-terraform/issues/240),
which [#225](https://github.com/NerdIT-Tech/infra-terraform/issues/225)
decision 8 raised. Gathered Dec 19, 2026, against `origin/main` at the time.

## Question

Should the `infra-terraform-plan` role's OpenID Connect (OIDC) trust policy also
require named workflows through the `job_workflow_ref` claim? The
`modules/aws/tf-iams` module already supports this through `plan_workflows`,
but its note says nobody has checked the claim against this org's immutable
subject claims.

## Answer

Yes, add it, after one check against a live token. The condition closes one
real gap: **`scorecard.yml` can assume the plan role today.** Its job requests
`id-token: write`, runs on push to `main` and on schedule, and calls the
third-party `ossf/scorecard-action`. Its token's subject is
`repo:NerdIT-Tech@*/infra-terraform@*:ref:refs/heads/main`, which the plan
trust accepts through `plan_refs = ["main"]`. With the plan role, a compromised
action could read state and take or delete the `.tflock` and `.planlock`
objects.

The condition doesn't help against pull request code. A `pull_request` run
reads its workflow file from the PR's merge commit. Anyone who can push a
branch can edit `terraform-pr.yml` and keep its name, and the name is all the
condition checks.

To admit exactly the intended workflows, set this in `trust-root.tf`:

```hcl
plan_workflows = [
  "terraform-pr.yml",
  "terraform-plan-command.yml",
  "terraform-apply.yml",
  "terraform-drift.yml",
  "<plan producer file>.yml", # the #225 workflow_run producer, once it exists
]
```

The module expands each entry to
`NerdIT-Tech/infra-terraform/.github/workflows/<file>@*` and tests it with
`StringLike`. The issue's list leaves out `terraform-plan-command.yml`, which
assumes the plan role directly. See [Who assumes the plan role
today](#who-assumes-the-plan-role-today).

## Findings

### What `job_workflow_ref` contains

GitHub documents the claim narrowly. Its claims table says: "For jobs using a
reusable workflow, the ref path to the reusable workflow"
([OIDC reference, Custom claims provided by
GitHub](https://docs.github.com/en/actions/reference/security/oidc)). The
reusable workflows page adds: "The `workflow`, `ref`, and other attributes
describe the caller workflow, while `job_workflow_ref` refers to the called
workflow" ([OIDC with reusable
workflows](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-with-reusable-workflows)).
Its example value is
`octo-org/octo-automation/.github/workflows/oidc.yml@refs/heads/main`.

GitHub's docs don't say what the claim holds for a job that calls no reusable
workflow. Two primary sources point to the same answer: the token carries the
claim, and its value equals `workflow_ref`.

- GitHub's OIDC discovery document lists `job_workflow_ref` and
  `job_workflow_sha` in `claims_supported`, next to `workflow_ref`
  ([`/.well-known/openid-configuration`](https://token.actions.githubusercontent.com/.well-known/openid-configuration)).
- Sigstore Fulcio builds its certificate's Build Signer URI from
  `job_workflow_ref` for every GitHub Actions token. It says that URI "Can be
  the same as Build Config URI," which comes from `workflow_ref`
  ([Fulcio OID info](https://github.com/sigstore/fulcio/blob/main/docs/oid-info.md)).

**This part is inference, not documentation.** The [live-token
check](#before-you-apply) confirms it.

`workflow_ref` has the form `OWNER/REPO/.github/workflows/FILE@REF`. Its
documented example is
`octocat/hello-world/.github/workflows/my-workflow.yml@refs/heads/my_branch`.
`REF` is the run's `GITHUB_REF`, which depends on the event.

### Value by event

The following table gives `GITHUB_REF` and where the workflow file comes from
for each event, from [Events that trigger
workflows](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows).
The expected `job_workflow_ref` suffix follows from it.

| Event | `GITHUB_REF` | Workflow file comes from | Expected `job_workflow_ref` suffix |
| --- | --- | --- | --- |
| `pull_request` | `refs/pull/N/merge` | The PR's merge commit, so PR content | `@refs/pull/N/merge` |
| `pull_request`, closed without merging | `refs/pull/N/merge` | The PR's merge commit | `@refs/pull/N/merge` |
| `push` | The updated ref | The pushed commit | `@refs/heads/main` for a push to `main` |
| `schedule` | Default branch | Default branch only ("only run on the default branch") | `@refs/heads/main` |
| `workflow_dispatch` | The dispatched branch or tag | That branch or tag; the file must also exist on the default branch | `@refs/heads/<dispatched branch>` |
| `workflow_run` | Default branch | Default branch only | `@refs/heads/main` |
| `issue_comment` | Default branch | Default branch only | `@refs/heads/main` |

Two points matter for trust:

- **Only `pull_request` runs use PR content.** Every other event here runs a
  file from `main`, or from a branch that already fails the `sub` condition.
  Even `workflow_dispatch` on another branch presents `ref:refs/heads/<other>`,
  which the plan trust rejects.
- **For `pull_request`, the name check can't stop an edit.** A PR can change
  what `terraform-pr.yml` does while its file name, and so its
  `job_workflow_ref` prefix, stays the same.

### Usable as an AWS IAM condition key

Yes. The AWS condition-key reference has a GitHub tab that maps
`job_workflow_ref` to the AWS STS key of the same name. It also lists
`workflow`, `ref`, `repository`, `repository_id`, `repository_owner_id`,
`actor`, `actor_id`, `environment`, and `enterprise_id`. All of them are
"Available in session: No." That means you can use them only in a role trust
policy for `AssumeRoleWithWebIdentity`, which is where `tf-iams` puts them
([IAM and AWS STS condition context
keys](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_iam-condition-keys.html)).
The full key is `token.actions.githubusercontent.com:job_workflow_ref`.

`workflow_ref` isn't in the AWS list, so `job_workflow_ref` is the only
file-path claim AWS can test.

### Immutable subject claims don't change it

GitHub's changelog says the change affects "the default `sub` (subject)
claim," which gains "immutable owner and repository IDs." An editor's note on
Jun 10, 2026 changed the separator to `@` ([Immutable subject claims for
GitHub Actions OIDC
tokens](https://github.blog/changelog/2026-04-23-immutable-subject-claims-for-github-actions-oidc-tokens/)).
The OIDC reference describes the format only for `sub`:
`repo:OWNER@OWNER-ID/REPO@REPO-ID:ref:refs/heads/BRANCH`. It says the IDs "are
always included in the `repo` segment of the `sub` claim"
([OIDC reference, Immutable subject
claims](https://docs.github.com/en/actions/reference/security/oidc)).

Neither source mentions `job_workflow_ref`, `workflow_ref`, or `repository`.
The documented example values for `job_workflow_ref` carry no IDs. So
`job_workflow_ref` should keep the plain `NerdIT-Tech/infra-terraform/...`
form, and the module's pattern matches it.

If GitHub ever added IDs to this claim, the pattern would stop matching.
Every plan run would then fail with an STS `AccessDenied`. The failure is
closed: it denies access and admits nobody. You can't fix it by adding `@*`
after the owner and repo, as ADR-0004 does for `sub`, without also loosening
the match.

`job_workflow_ref` names the repository, not its IDs, so on its own it would
be open to the rename risk that immutable claims fix. This doesn't matter
here: the `sub` condition still applies alongside it and still carries the
IDs.

### Who assumes the plan role today

The following jobs on `main` assume `TF_AWS_PLAN_ROLE_ARN`:

| Workflow | Job | How | Trigger | `sub` shape matched |
| --- | --- | --- | --- | --- |
| `terraform-pr.yml` (`Terraform PR`) | `plan` | `./.github/actions/terraform-job`, `role: plan` | `pull_request` | `:pull_request` |
| `terraform-apply.yml` (`Terraform Apply`) | `plan` | `./.github/actions/terraform-job`, `role: plan` | `push` to `main`, `workflow_dispatch` | `:ref:refs/heads/main` |
| `terraform-drift.yml` (`Terraform drift`) | `drift` | `./.github/actions/terraform-job`, `role: plan` | `schedule`, `workflow_dispatch` | `:ref:refs/heads/main` |
| `terraform-plan-command.yml` (`Terraform Plan Command`) | `command` | `aws-actions/configure-aws-credentials` directly | `issue_comment` | `:ref:refs/heads/main` |
| `terraform-plan-command.yml` | `release-on-close` | `aws-actions/configure-aws-credentials` directly | `pull_request` closed unmerged | `:pull_request` |

The planned #225 plan producer is a `workflow_run` workflow defined on `main`.
It presents `:ref:refs/heads/main`, which `plan_refs` already admits, and
`job_workflow_ref` `.../<producer>.yml@refs/heads/main`.

The following workflow can obtain a matching token but doesn't use the plan
role:

| Workflow | Trigger | Why it matches today |
| --- | --- | --- |
| `scorecard.yml` | `push` to `main`, `schedule`, `branch_protection_rule` | `id-token: write` (for `publish_results`), and every trigger presents `:ref:refs/heads/main` |

No other workflow requests `id-token: write`.

### Condition values

#### Values the module can express now

`plan_workflows` takes file names, and the module appends `@*`. The five names
in [Answer](#answer) admit the five workflows in the table and reject
`scorecard.yml`, and any other workflow added later. The new condition and the
`sub` condition both apply, so a run must pass both.

This leaves one cross-combination open: a PR can add a `pull_request` trigger
to a branch copy of `terraform-drift.yml`, and that run passes both
conditions. It gains nothing that editing `terraform-pr.yml` doesn't already
give, so the looser form loses no real protection.

#### Tighter values, if you want them later

The following values pin each workflow to the refs it really runs on:

```text
NerdIT-Tech/infra-terraform/.github/workflows/terraform-pr.yml@refs/pull/*/merge
NerdIT-Tech/infra-terraform/.github/workflows/terraform-plan-command.yml@refs/pull/*/merge
NerdIT-Tech/infra-terraform/.github/workflows/terraform-plan-command.yml@refs/heads/main
NerdIT-Tech/infra-terraform/.github/workflows/terraform-apply.yml@refs/heads/main
NerdIT-Tech/infra-terraform/.github/workflows/terraform-drift.yml@refs/heads/main
NerdIT-Tech/infra-terraform/.github/workflows/<producer>.yml@refs/heads/main
```

These values need a module change, because `tf-iams` always appends `@*`. They
also add little: the `sub` condition already pins the ref to `main` or to a
pull request. Within one statement, IAM can't pair a `sub` value with a
`job_workflow_ref` value; to do that, you need one trust statement per pair.

## Before you apply

1. **Decode one real token.** In a throwaway branch, add a step to a
   `pull_request` job and to a `main` job, such as `workflow_dispatch` on
   `terraform-drift.yml`. The step requests the OIDC token and prints its
   decoded payload, not the token itself. Confirm that `job_workflow_ref` is
   present and equals `workflow_ref` in both runs, and that it carries no `@ID`
   segments. This check is the one the `plan_workflows` note asks for.
2. **Apply by hand.** `trust-root.tf` changes need a hand-apply (ADR-0003). A
   wrong value denies every plan run until you fix it. The solo maintainer can
   recover with admin credentials.
3. **Update the guard.** `.github/scripts/check-oidc-trust-contract.py` checks
   the role config against the apply workflow only. Extend it so that every
   workflow that assumes the plan role appears in `plan_workflows`, and the
   reverse. Without that check, the producer from #225, or a renamed file,
   fails only at run time.
4. **Update ADR-0004 and the `plan_workflows` note** in
   `modules/aws/tf-iams/variables.tf` with the verified claim shape.

## Related observations

- **`release-on-close` runs PR content.** It's a `pull_request` (`closed`)
  job, so it runs the PR's copy of `terraform-plan-command.yml`, unlike the
  `command` job, whose file comes from `main`. A PR can change what this job
  does with the plan role. This risk is the same one `terraform-pr.yml`
  already carries, so the job adds no new access. Moving it to
  `pull_request_target` would make it run `main`'s copy.
- **The larger win comes later.** After #225 moves the saved-plan build to a
  `main`-defined `workflow_run` producer, check whether any job still needs
  the plan role under a `pull_request` subject. If none does, removing the
  `:pull_request` subject from the plan trust protects more than any
  `job_workflow_ref` value, because it stops PR-authored code from reaching
  AWS at all.
- **Scorecard is pinned to a tag.** `ossf/scorecard-action@v2.6.0` is a tag,
  not a commit SHA. The `job_workflow_ref` condition removes its path to the
  plan role either way.

## Sources

- GitHub Docs: [OpenID Connect reference](https://docs.github.com/en/actions/reference/security/oidc), sections on custom claims and immutable subject claims
- GitHub Docs: [OIDC with reusable workflows](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-with-reusable-workflows)
- GitHub Docs: [Events that trigger workflows](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows)
- GitHub: [OIDC discovery document](https://token.actions.githubusercontent.com/.well-known/openid-configuration), `claims_supported`
- GitHub Changelog: [Immutable subject claims for GitHub Actions OIDC tokens](https://github.blog/changelog/2026-04-23-immutable-subject-claims-for-github-actions-oidc-tokens/), Apr 23, 2026, with an editor's note from Jun 10, 2026
- AWS IAM User Guide: [IAM and AWS STS condition context keys](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_iam-condition-keys.html), GitHub tab
- Sigstore Fulcio: [OID information](https://github.com/sigstore/fulcio/blob/main/docs/oid-info.md), Build Signer URI and Build Config URI
- This repo: `modules/aws/tf-iams/main.tf`, `modules/aws/tf-iams/variables.tf`, `trust-root.tf`, `docs/adr/0004-ci-role-trust.md`, and `.github/workflows/*.yml`
