# ADR-0035: One Terraform-changing PR plans at a time, via an opt-in `/plan` and an S3 plan lock

**Status:** Accepted — amends 0024, 0005, 0037; extends 0004
**Date:** 2026-12-15

## Context

`terraform-pr.yml` planned every Terraform-changing PR on every push, so
several PRs could hold live plans against the same state at once. The first
one to apply made every other plan stale, and the author found out only when
`terraform apply` rejected the saved plan (ADR-0004) or when strict
branch protection forced a rebase. Ordering between PRs existed only by
accident: both workflows share the `terraform-state` concurrency group, which
queues runs but keeps one pending run per group and cancels older pending
ones, with no message telling the author why.

The goal is early, visible serialization. It is not a new safety mechanism:
the frozen-plan gate (ADR-0003/0004) is unchanged and remains the safety net.

## Decision

A repo-wide **plan lock** (see `GLOSSARY.md`) is one S3 object,
`<state key>.planlock`, next to the state. Acquisition is an S3 conditional
write (`If-None-Match: *`), the same primitive as `use_lockfile` (ADR-0010),
so two PRs racing for it can't both win. The logic is the
`terraform-plan-lock-acquire`, `-check` and `-release` composite actions in
`NerdIT-Tech/.github` (ADR-0021), one action per operation so each is released
and pinned on its own.

- **Scope:** only PRs whose diff touches Terraform files (the existing
  `tf-changed` filter, defined once in `.github/terraform-changed-filter.yml`, ADR-0037). Every other PR still runs `Plan` as a green no-op, so
  ADR-0024's guarantee that the required check always reports holds.
- **Opt-in:** a terraform-changing PR does not plan on push. It comments
  `/plan` (write access required). Before that, `Plan` **fails** with
  "No plan yet. Comment `/plan`" and takes no lock.
- **Acquire:** `terraform-plan-command.yml` handles `/plan`. It takes the lock
  and re-runs the PR's own `terraform-pr.yml` run, so the plan executes under
  the PR's normal OIDC trust. The command workflow never checks out PR code.
- **Holder PR:** once it holds the lock it re-plans automatically on each
  push, and keeps the lock even when its plan fails, so the author can fix and
  re-plan without losing their place.
- **Blocked PR:** `Plan` fails fast, and the sticky comment (ADR-0005) names
  the holder. No `terraform plan` runs and nothing queues.
- **Release:** (1) the holder's apply **succeeds** (`terraform-apply.yml`),
  (2) the holder PR is closed without merging, (3) `/unlock`, which releases
  whoever holds it, or (4) a successful `workflow_dispatch` apply of `main`.
  There is no TTL.
- **Failed or rejected apply:** the lock stays held. `main` and live state have
  diverged, and letting another PR plan against that recreates the staleness
  this ADR removes.
- **No re-trigger on release:** blocked PRs are behind `main` after the holder
  merges, so `strict` makes them update their branch anyway. They then comment
  `/plan`, and the first one wins.
- **IAM:** `modules/aws/tf-iams` grants the plan and apply roles read, write
  and delete on `<state key>.planlock`, plus an `s3:ListBucket` statement
  (`StringEqualsIfExists` on `s3:prefix`). Without `ListBucket`, S3 answers a
  read of a missing key with 403 `AccessDenied` instead of 404, so "no lock"
  would be indistinguishable from "no access". The action treats
  `AccessDenied` as an error, never as free. `IfExists` is needed because a
  bare `GetObject` carries no `s3:prefix`, but it also lets a `ListBucket`
  call with no prefix through, so both roles can list the **key names** in the
  shared state bucket (other repos' included). They still can't read those
  objects: `GetObject` stays limited to this repo's own state, `.tflock` and
  `.planlock` keys. We accept that exposure; key names are not secret and the
  roles are already trusted with the shared bucket. `issue_comment` runs
  present the `ref:refs/heads/main` subject, which `plan_refs` already trusts.
- **Command replies:** `/plan` answers on the PR when it refuses or can't
  proceed (PR closed, fork PR, no Terraform files, lock held, lock not taken,
  no `Terraform PR` run, run still going, plan already current). Several
  reasons are reported together. `/unlock` confirms. Commenters without write
  access get no reply.
- **Waiting:** if the PR's run is still going, `/plan` waits up to 15 minutes
  (job limit 20) for it to finish, then re-runs it, because that run may have
  already failed the lock check. The plan artifact upload uses
  `overwrite: true` so a re-run attempt replaces the previous one.
- **Lock check failures:** `Plan` distinguishes a free lock ("No plan yet") from
  a held one and from a failed check (AWS error, empty status), which reports
  "Could not check the plan lock" and fails.
- **Sticky comment:** the explanation is posted under ADR-0005's sticky header,
  and the real plan replaces it later. See the amendment note in ADR-0005.
- **Terraform files:** the predicate is ADR-0037's
  `.github/terraform-changed-filter.yml`. Every file in it must also trigger
  `terraform-apply.yml`, because an apply run is what releases a merged PR's
  lock. ADR-0037 kept `.tflint.hcl` out of the apply paths; this ADR **amends**
  that and adds it, since otherwise a lint-config-only PR would take a lock
  that nothing releases. The cost is one apply with no changes on those rare
  merges.

### Rollout

This change can't plan itself. Its `.tf` edits make `Plan` require a lock that
needs the new IAM grant (hand-applied, ADR-0028), an unreleased action tag, and
a `/plan` command that only exists on `main` once merged. Ship it in order:

1. Release `terraform-plan-lock-acquire`, `-check` and `-release` in
   `NerdIT-Tech/.github`.
2. Hand-apply the `modules/aws/tf-iams` change on its own, with admin
   credentials, under the old workflows. Then confirm on the real bucket that
   a lock `check` with no lock present reports `free` and not `AccessDenied`.
3. Merge the workflow, ADR and glossary change, which touches no `.tf`, so
   `Plan` is a green no-op.

## Alternatives considered

- **PR label or tracking issue as the lock** — not atomic, so two PRs can both
  claim it, and anyone with triage access can edit it. Rejected.
- **Auto-plan on push, lock taken by the first plan** — an unreviewed push
  could take the lock, and every WIP push would. Rejected in favor of an
  explicit command.
- **TTL on the lock** — a silent policy that surprises people. Add one only if
  abandoned locks prove to be a real problem.
- **Re-run blocked PRs when the lock frees** — needs machinery to find and
  re-run failed `Plan` runs, for no gain over the update-branch push that
  `strict` already requires.
- **`/plan` as a `workflow_dispatch` plus commit status** — no comment
  surface, but clumsy to use and the status isn't the PR's own check.
- **GitHub merge queue / Atlantis** — heavier than a single-maintainer repo
  with one state warrants.

## Consequences

- Every Terraform-changing PR needs one `/plan` comment before it can merge.
  This amends ADR-0024: `Plan` still always reports, but for these PRs it
  reports a failure until the command runs.
- `Plan` also fails for a PR that holds no lock after the holder merged and
  applied. Update the branch and run `/plan` again.
- If a lock-holding PR drops its Terraform changes and merges, no apply runs
  and nothing releases the lock. Use `/unlock`.
- To free a wedged lock by hand, delete `<state key>.planlock` in the state
  bucket.
- `issue_comment` workflows run the default branch's copy of the file. A
  change to `terraform-plan-command.yml` takes effect only after it merges.
- Don't give `terraform-plan-command.yml` a PR-code checkout. It runs with the
  `main` OIDC subject and a write-scoped token; the plan belongs under the
  `pull_request` trust.
- The release path reads the lock and then deletes it, which isn't one
  conditional operation. That's acceptable because only the holder's own
  workflow, or an explicit `/unlock`, ever releases.
- The lock is coordination, not a security control. Code running under the plan
  role (any PR's own plan job) can already delete or forge the object, as it
  can `.tflock`.
- A manual `workflow_dispatch` apply releases whoever holds the lock, even a PR
  whose plan is still valid. That PR must `/plan` again if it was affected.
- `/plan` re-runs the PR's existing run, which keeps that run's merge ref. The
  plan can therefore be against a stale base. Updating the branch first, as
  `strict` already requires, avoids it, and the frozen-plan gate (ADR-0004)
  catches it at apply.
- A failed lock release after a successful apply fails the apply job and skips
  the sticky-comment cleanup. That's deliberate: a silent failure would leave a
  stuck lock.
- Comments from commenters without write access are ignored without a reply.
- A merged PR's apply can be cancelled while pending: the `terraform-state`
  concurrency group keeps one pending run and cancels older ones, and the
  release step runs only after a successful apply. The lock then stays held by
  the merged PR. Use `/unlock`. A later successful apply from `main` for a
  different PR does not release it.
- The `terraform-plan-lock-release` action must make release safe against a concurrent
  acquire: delete only if the object still names the releasing holder
  (conditional on its ETag). `release-on-close` and `/plan` are not serialized
  with each other, so this protection lives in the action. Verify it before
  the rollout in step 1.
- A forced release from `workflow_dispatch` has no `pr-number`; the action must
  accept `force: true` without one. Verify it before the rollout in step 1.
- `terraform-plan-command.yml` carries a copy of the predicate as a `grep`,
  because it never checks out code. `check-terraform-paths.py` (ADR-0037) does
  not cover it, so change the filter file and that grep together.
- The `terraform-state` concurrency group stays. Blocked PRs now fail fast,
  so the group no longer hides a stale run behind a queue.
