# ADR-0010: One Terraform-changing PR plans at a time, via `/plan` and an S3 plan lock

**Status:** Accepted

## Decision

- The **plan lock** (`GLOSSARY.md`) is one S3 object, `<state key>.planlock`,
  next to the state. It's taken with a conditional write
  (`If-None-Match: *`), so two PRs racing for it can't both win. The logic is
  the `terraform-plan-lock-acquire`, `-check` and `-release` actions in
  `NerdIT-Tech/.github` (ADR-0007).
- The actions return decisions, not just lock states, and the workflows
  branch on those. `-check` returns `may-plan` and, when that's `false`, the
  `message` that `Plan` posts as its sticky comment. `-acquire` returns
  `acquired` and, when that's `false`, the `message` that `/plan` posts as its
  refusal. The text of both messages, including the `/plan` and `/unlock`
  advice, lives upstream. `status` stays an output: `/plan` reads it only to
  tell a lock this PR already held (`self`) from a new one.
- Only Terraform-changing PRs (`.github/terraform-changed-filter.yml`,
  ADR-0002) take part. Such a PR doesn't plan on push: `Plan` **fails** with
  "No plan yet" until someone with write access comments `/plan`.
- `terraform-plan-command.yml` handles `/plan`: it takes the lock and re-runs
  the PR's own `Terraform PR` run, so the plan runs under the PR's OIDC trust.
  It never checks out PR code.
- The holder PR re-plans on each push and keeps the lock even when its plan
  fails. Any other PR's `Plan` fails fast, and the sticky comment names the
  holder.
- The lock is released only by: the holder's **successful** apply, the holder
  closing unmerged, `/unlock`, or a successful `workflow_dispatch` apply
  (which releases whoever holds it). A failed apply keeps it held. No TTL.
- These release rules stay in the workflows, as `if:` conditions and the
  `-release` action's `pr-number` and `force` inputs. Only the workflows see
  whether an apply succeeded or a PR merged, and a `reason` input would map
  back onto `force` without removing any condition.
- Finding and re-running the PR's `Terraform PR` run after `/plan` stays in
  `terraform-plan-command.yml`. It calls the GitHub API with an
  `actions: write` token, and the lock actions touch only S3.
- The plan and apply roles (`modules/aws/tf-iams`) may read, write and delete
  `.planlock`, and have `s3:ListBucket` with `StringEqualsIfExists` on
  `s3:prefix`, so a missing lock reads as 404, not 403.

## Why

Concurrent PR plans against one state went stale as soon as one applied, and
authors found out only at apply time. The lock makes the serialization early
and visible. The frozen-plan gate (ADR-0002) stays the safety net.

## Rejected alternatives

- **Label or tracking issue as the lock:** not atomic.
- **Lock taken by the first auto-plan on push:** every WIP push would claim it.
- **TTL:** a silent policy; add one only if abandoned locks become a problem.
- **Re-run blocked PRs on release:** `strict` already forces an update push.
- **Merge queue or Atlantis:** too heavy for one maintainer and one state.

## Tripwires

- Every file in the filter must also trigger `terraform-apply.yml`, because an
  apply is what releases a merged PR's lock. That's why `.tflint.hcl` is an
  apply path.
- `terraform-plan-command.yml` decides whether a PR is Terraform-changing by
  piping the PR's file list into `.github/scripts/terraform_changed.py`. It
  reads the filter and the script from a sparse checkout of the default
  branch, so a PR can't change the answer for itself. The `terraform-paths`
  check tests that the workflow still calls the script.
- `issue_comment` workflows run `main`'s copy of the file. Never give
  `terraform-plan-command.yml` a PR-code checkout: it has the `main` OIDC
  subject and a write-scoped token. Its only checkout is the default
  branch, limited to those two files, without persisted credentials.
- A lock outlives its PR when the PR drops its Terraform changes before
  merging, or its pending apply is replaced in the `terraform-apply` group.
  Use `/unlock`, or delete `<state key>.planlock` by hand.
- A failed release after a successful apply fails the job and skips the
  sticky-comment cleanup, on purpose: a silent failure leaves a stuck lock.
- `ListBucket` with `IfExists` lets both roles list key names in the shared
  bucket. Accepted: they still can't read other repos' objects.
- The release action deletes only if the object still names the releaser
  (ETag-conditional); `/plan` and release-on-close aren't serialized.
- The lock is coordination, not a security control: any plan job can delete
  or forge it, as it can `.tflock`.
- The `message` outputs name `/plan` and `/unlock`. Renaming either command
  here needs a matching upstream release, or the comments give the wrong
  advice.
