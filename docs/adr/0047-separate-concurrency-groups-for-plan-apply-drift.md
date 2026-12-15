# ADR-0047: Plan, apply and drift run in separate concurrency groups

**Status:** Accepted — amends 0010, 0039
**Date:** 2026-12-15

## Context

`terraform-pr.yml`, `terraform-apply.yml` and `terraform-drift.yml` shared one
workflow-level group, `terraform-state`, with `cancel-in-progress: false`. The
apply job holds the group while it waits on `environment: production`. GitHub
keeps at most one *pending* run per group and cancels the older pending run
when a newer one arrives. So with merge A's apply waiting for approval and
merge B's apply pending, any push to any PR queued a plan run that replaced
B and cancelled it. B's reviewed plan (ADR-0004) never applied; its changes
shipped later inside another PR's apply, under a review that did not cover
them. Every PR's required `Plan` check also sat queued for as long as an
apply waited for approval (#137). Since ADR-0010 the S3 backend's
`use_lockfile` already arbitrates concurrent state access, so the group was
not the only protection against corruption.

## Decision

- `terraform-apply.yml` uses group `terraform-apply`, `cancel-in-progress:
  false`. Only applies may enter it, so nothing but another apply can replace
  a pending apply.
- `terraform-pr.yml` uses group `terraform-plan-${{ github.ref }}` with
  `cancel-in-progress: true`. A new push to a PR cancels that PR's stale plan;
  other PRs' plans are unaffected and never wait on an apply.
- `terraform-drift.yml` uses group `terraform-drift`, `cancel-in-progress:
  false`.
- The apply job passes `-lock-timeout=5m`, so a plan holding the S3 lock when
  an apply starts delays it instead of failing it.
- The PR plan job releases the S3 lock (`terraform-release-lock`) only when
  the plan step did not succeed. Terraform releases its own lock on success,
  and the object may now belong to a concurrent apply.

## Alternatives considered

- **Keep one group, set `cancel-in-progress: true`.** Rejected: it cancels
  a running apply on the next push.
- **Queue every apply (not just the latest).** Not possible with GitHub
  concurrency, which keeps one pending run. If two pending applies must both
  survive, that needs a different mechanism and a new issue.
- **Change the shared `terraform-release-lock` action to check lock
  ownership.** The right fix for the residual risk below, but the action
  lives in `NerdIT-Tech/.github`, outside this change.

## Consequences

- PR `Plan` checks start immediately while an apply waits for approval.
- A PR plan or drift run can overlap an apply. Plans never write state, and
  there is still one writer at a time, so state is not corrupted; the worst
  outcome is a plan reading state mid-apply, or an apply waiting up to five
  minutes for the lock.
- Residual risk: a PR plan that is cancelled or fails runs the unconditional
  `terraform-release-lock`, which removes `<key>.tflock` whoever owns it. That
  can delete a running apply's lock and let a plan read state mid-apply. The
  drift job still releases the lock `always()`. Making the action
  ownership-aware is a follow-up in `NerdIT-Tech/.github`.
- Only apply (and `workflow_dispatch` of apply) may use group
  `terraform-apply`. Adding another workflow to it reintroduces #137.
